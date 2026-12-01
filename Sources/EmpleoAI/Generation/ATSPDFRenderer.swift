import CoreGraphics
import CoreText
import EmpleoCore
import Foundation

public enum ATSPDFRenderer {
    public static func render(profile: CandidateProfile, cv: TailoredCV) throws -> Data {
        let pageWidth: CGFloat = 595.28 // A4 points
        let pageHeight: CGFloat = 841.89
        let margin: CGFloat = 46.0
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw AIError.invalidResponse("No se pudo inicializar el contexto PDF CoreText.")
        }

        let attributedText = buildAttributedResume(profile: profile, cv: cv)
        let framesetter = CTFramesetterCreateWithAttributedString(attributedText)
        let textRect = CGRect(
            x: margin,
            y: margin,
            width: pageWidth - margin * 2,
            height: pageHeight - margin * 2
        )

        var currentIndex: CFIndex = 0
        let totalLength = attributedText.length

        while currentIndex < totalLength {
            context.beginPDFPage(nil)
            let path = CGMutablePath()
            path.addRect(textRect)
            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: currentIndex, length: 0),
                path,
                nil
            )
            CTFrameDraw(frame, context)
            let visibleRange = CTFrameGetVisibleStringRange(frame)
            context.endPDFPage()

            if visibleRange.length <= 0 {
                break
            }
            currentIndex += visibleRange.length
        }

        context.closePDF()
        return pdfData as Data
    }

    private static func buildAttributedResume(profile: CandidateProfile, cv: TailoredCV) -> NSAttributedString {
        let output = NSMutableAttributedString()

        let titleFont = CTFontCreateWithName("Helvetica-Bold" as CFString, 18, nil)
        let subtitleFont = CTFontCreateWithName("Helvetica-Bold" as CFString, 12, nil)
        let sectionFont = CTFontCreateWithName("Helvetica-Bold" as CFString, 11.5, nil)
        let bodyFont = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
        let metaFont = CTFontCreateWithName("Helvetica-Oblique" as CFString, 9.5, nil)

        func appendLine(_ text: String, font: CTFont, spaceAfter: CGFloat = 4) {
            var spacing = spaceAfter
            var lineSpacing: CGFloat = 2.5
            let settings: [CTParagraphStyleSetting] = [
                withUnsafePointer(to: &spacing) { ptr in
                    CTParagraphStyleSetting(
                        spec: .paragraphSpacing,
                        valueSize: MemoryLayout<CGFloat>.size,
                        value: ptr
                    )
                },
                withUnsafePointer(to: &lineSpacing) { ptr in
                    CTParagraphStyleSetting(
                        spec: .lineSpacingAdjustment,
                        valueSize: MemoryLayout<CGFloat>.size,
                        value: ptr
                    )
                }
            ]
            let paragraphStyle = CTParagraphStyleCreate(settings, settings.count)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraphStyle
            ]
            output.append(NSAttributedString(string: text + "\n", attributes: attrs))
        }

        appendLine(profile.fullName.isEmpty ? "Candidato" : profile.fullName, font: titleFont, spaceAfter: 2)
        appendLine(cv.targetTitle, font: subtitleFont, spaceAfter: 3)

        var contacts = [profile.location, profile.email, profile.phone, profile.personalWebsite, profile.portfolioURL, profile.gitHubURL, profile.linkedInURL]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if let schedule = profile.contactSchedule?.trimmingCharacters(in: .whitespacesAndNewlines), !schedule.isEmpty {
            contacts.append("Horario de contacto: \(schedule)")
        }
        if !contacts.isEmpty {
            appendLine(contacts.joined(separator: " | "), font: metaFont, spaceAfter: 10)
        }

        appendLine("RESUMEN PROFESIONAL", font: sectionFont, spaceAfter: 3)
        appendLine(cv.professionalSummary, font: bodyFont, spaceAfter: 10)

        if !cv.highlightedSkills.isEmpty {
            appendLine("COMPETENCIAS CLAVE", font: sectionFont, spaceAfter: 3)
            appendLine(cv.highlightedSkills.joined(separator: " • "), font: bodyFont, spaceAfter: 10)
        }

        if !cv.tailoredExperiences.isEmpty {
            appendLine("EXPERIENCIA PROFESIONAL", font: sectionFont, spaceAfter: 4)
            for exp in cv.tailoredExperiences {
                let end = exp.endDate ?? (exp.isCurrent ? "Actualidad" : "")
                appendLine("\(exp.role) — \(exp.company) (\(exp.startDate) – \(end))", font: subtitleFont, spaceAfter: 2)
                if !exp.location.isEmpty {
                    appendLine(exp.location, font: metaFont, spaceAfter: 2)
                }
                if !exp.summary.isEmpty {
                    appendLine(exp.summary, font: bodyFont, spaceAfter: 2)
                }
                for bullet in exp.highlights {
                    appendLine("• \(bullet)", font: bodyFont, spaceAfter: 2)
                }
                appendLine("", font: bodyFont, spaceAfter: 4)
            }
        }

        if !cv.education.isEmpty {
            appendLine("FORMACIÓN", font: sectionFont, spaceAfter: 3)
            for edu in cv.education {
                appendLine("• \(edu.degree) — \(edu.institution) (\(edu.startYear)–\(edu.endYear ?? ""))", font: bodyFont, spaceAfter: 3)
            }
            appendLine("", font: bodyFont, spaceAfter: 4)
        }

        if !cv.languages.isEmpty {
            appendLine("IDIOMAS", font: sectionFont, spaceAfter: 3)
            appendLine(cv.languages.map { "\($0.language): \($0.minimumLevel.rawValue)" }.joined(separator: " | "), font: bodyFont, spaceAfter: 8)
        }

        if !cv.projects.isEmpty {
            appendLine("PORTFOLIO Y PROYECTOS", font: sectionFont, spaceAfter: 3)
            for project in cv.projects {
                let urlText = project.url.map { " (\($0))" } ?? ""
                appendLine("• \(project.name)\(urlText): \(project.description)", font: bodyFont, spaceAfter: 3)
            }
        }

        return output
    }
}

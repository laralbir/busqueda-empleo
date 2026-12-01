import AppKit
import EmpleoCore
import SwiftUI
import UniformTypeIdentifiers

struct ProfileView: View {
    @Bindable var appState: AppState
    @State private var newSkillName = ""
    @State private var newSkillYears = 3.0
    @State private var newLangName = "Inglés"
    @State private var newLangLevel: LanguageLevel = .b2

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Perfil Profesional del Candidato")
                        .font(.title2.bold())
                    Spacer()
                    Button("Importar desde CV (PDF/MD/TXT)") {
                        pickCVFile()
                    }
                    .disabled(appState.isBusy)
                    Button("Guardar Perfil") {
                        Task { await appState.saveProfile() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox("Datos Personales y Enlaces") {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow {
                            Text("Nombre completo").frame(width: 140, alignment: .trailing)
                            TextField("Nombre", text: $appState.profile.fullName)
                        }
                        GridRow {
                            Text("Titular").frame(width: 140, alignment: .trailing)
                            TextField("Ej. Senior Swift & macOS Developer", text: $appState.profile.headline)
                        }
                        GridRow {
                            Text("Email").frame(width: 140, alignment: .trailing)
                            TextField("email@ejemplo.com", text: $appState.profile.email)
                        }
                        GridRow {
                            Text("Teléfono").frame(width: 140, alignment: .trailing)
                            TextField("+34 ...", text: $appState.profile.phone)
                        }
                        GridRow {
                            Text("Horario de contacto").frame(width: 140, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 4) {
                                TextField("Ej. L–V de 18:00 a 20:30 (o por email)", text: bindingOpt($appState.profile.contactSchedule))
                                HStack(spacing: 6) {
                                    Button("L–V 18:00–20:30") {
                                        appState.profile.contactSchedule = "L–V de 18:00 a 20:30"
                                    }
                                    Button("Mediodía 14:00–15:30 y >18:00") {
                                        appState.profile.contactSchedule = "L–V 14:00–15:30 y a partir de 18:00"
                                    }
                                    Button("Preferible email / WhatsApp") {
                                        appState.profile.contactSchedule = "Preferible contacto previo por email o WhatsApp"
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        GridRow {
                            Text("Ubicación").frame(width: 140, alignment: .trailing)
                            TextField("Madrid, España", text: $appState.profile.location)
                        }
                        GridRow {
                            Text("Web personal").frame(width: 140, alignment: .trailing)
                            TextField("https://tuweb.dev", text: bindingOpt($appState.profile.personalWebsite))
                        }
                        GridRow {
                            Text("Portfolio").frame(width: 140, alignment: .trailing)
                            TextField("https://portfolio.dev", text: bindingOpt($appState.profile.portfolioURL))
                        }
                        GridRow {
                            Text("GitHub").frame(width: 140, alignment: .trailing)
                            TextField("https://github.com/usuario", text: bindingOpt($appState.profile.gitHubURL))
                        }
                        GridRow {
                            Text("LinkedIn").frame(width: 140, alignment: .trailing)
                            TextField("https://linkedin.com/in/usuario", text: bindingOpt($appState.profile.linkedInURL))
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .padding(6)
                }

                GroupBox("Resumen Profesional") {
                    TextEditor(text: $appState.profile.summary)
                        .frame(minHeight: 80)
                }

                GroupBox("Habilidades") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Nueva habilidad (ej. SwiftUI)", text: $newSkillName)
                                .textFieldStyle(.roundedBorder)
                            Stepper("\(Int(newSkillYears)) años", value: $newSkillYears, in: 0...40, step: 1)
                            Button("Añadir") {
                                let clean = newSkillName.trimmingCharacters(in: .whitespaces)
                                guard !clean.isEmpty else { return }
                                appState.profile.skills.append(SkillItem(name: clean, yearsOfExperience: newSkillYears))
                                newSkillName = ""
                            }
                        }
                        ForEach(appState.profile.skills) { skill in
                            HStack {
                                Text("\(skill.name) · \(Int(skill.yearsOfExperience)) años")
                                Spacer()
                                Button(role: .destructive) {
                                    appState.profile.skills.removeAll { $0.id == skill.id }
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                    .padding(4)
                }

                GroupBox("Idiomas del Candidato") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Idioma", text: $newLangName)
                                .textFieldStyle(.roundedBorder)
                            Picker("Nivel", selection: $newLangLevel) {
                                ForEach(LanguageLevel.allCases, id: \.self) { level in
                                    Text(level.rawValue).tag(level)
                                }
                            }
                            .frame(width: 100)
                            Button("Añadir") {
                                let clean = newLangName.trimmingCharacters(in: .whitespaces)
                                guard !clean.isEmpty else { return }
                                appState.profile.languages.append(LanguageRequirement(language: clean, minimumLevel: newLangLevel))
                            }
                        }
                        ForEach(appState.profile.languages) { lang in
                            HStack {
                                Text("\(lang.language): \(lang.minimumLevel.rawValue)")
                                Spacer()
                                Button(role: .destructive) {
                                    appState.profile.languages.removeAll { $0.id == lang.id }
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                    .padding(4)
                }

                GroupBox("Experiencia Laboral") {
                    VStack(alignment: .leading, spacing: 10) {
                        Button("Añadir Experiencia") {
                            appState.profile.experiences.append(
                                WorkExperience(role: "Puesto", company: "Empresa", startDate: "2024-01", isCurrent: true)
                            )
                        }
                        ForEach($appState.profile.experiences) { $exp in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    TextField("Cargo", text: $exp.role)
                                    TextField("Empresa", text: $exp.company)
                                    TextField("Inicio (YYYY-MM)", text: $exp.startDate)
                                    TextField("Fin", text: bindingOpt($exp.endDate))
                                    Button(role: .destructive) {
                                        let id = exp.id
                                        appState.profile.experiences.removeAll { $0.id == id }
                                    } label: { Image(systemName: "trash") }
                                }
                                TextField("Resumen / logros", text: $exp.summary)
                            }
                            .textFieldStyle(.roundedBorder)
                            Divider()
                        }
                    }
                    .padding(4)
                }

                GroupBox("Formación") {
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Añadir Formación") {
                            appState.profile.education.append(
                                EducationItem(degree: "Titulación", institution: "Centro / Universidad", startYear: "2018", endYear: "2022")
                            )
                        }
                        ForEach($appState.profile.education) { $edu in
                            HStack {
                                TextField("Título", text: $edu.degree)
                                TextField("Institución", text: $edu.institution)
                                TextField("Inicio", text: $edu.startYear).frame(width: 70)
                                TextField("Fin", text: bindingOpt($edu.endYear)).frame(width: 70)
                                Button(role: .destructive) {
                                    let id = edu.id
                                    appState.profile.education.removeAll { $0.id == id }
                                } label: { Image(systemName: "trash") }
                            }
                            .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(4)
                }

                GroupBox("Proyectos / Portfolio") {
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Añadir Proyecto") {
                            appState.profile.projects.append(
                                PortfolioProject(name: "Nuevo Proyecto", url: "https://", description: "Descripción")
                            )
                        }
                        ForEach($appState.profile.projects) { $proj in
                            HStack {
                                TextField("Nombre", text: $proj.name)
                                TextField("URL", text: bindingOpt($proj.url))
                                TextField("Descripción", text: $proj.description)
                                Button(role: .destructive) {
                                    let id = proj.id
                                    appState.profile.projects.removeAll { $0.id == id }
                                } label: { Image(systemName: "trash") }
                            }
                            .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(4)
                }
            }
            .padding()
        }
    }

    private func bindingOpt(_ binding: Binding<String?>) -> Binding<String> {
        Binding(
            get: { binding.wrappedValue ?? "" },
            set: { binding.wrappedValue = $0.isEmpty ? nil : $0 }
        )
    }

    private func pickCVFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.pdf, .plainText]
        if let mdType = UTType(filenameExtension: "md") {
            types.append(mdType)
        }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK, let url = panel.url {
            Task { await appState.importProfileFromCV(url: url) }
        }
    }
}

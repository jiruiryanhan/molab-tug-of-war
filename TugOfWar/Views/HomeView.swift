import SwiftUI
import PhotosUI

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var codeText = ""
    @State private var showPractice = false
    @State private var nfc = NFCService()

    private var typedCode: String? { RoomCode.normalize(codeText) }

    var body: some View {
        NavigationStack {
            Form {
                ProfileSection()

                Section {
                    Button {
                        Task { await app.createRoom() }
                    } label: {
                        Label("Create a Room", systemImage: "plus")
                    }
                    .disabled(!app.isOnline || app.busy)

                    LabeledContent("Room Code") {
                        TextField("ABCD", text: $codeText)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .monospaced()
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.join)
                            .onSubmit(joinTypedCode)
                    }

                    Button("Join Room", action: joinTypedCode)
                        .disabled(!app.isOnline || app.busy || typedCode == nil)

                    if NFCService.isAvailable {
                        Button {
                            nfc.scanForJoinLink { url in
                                if let url { app.handle(url: url) }
                            }
                        } label: {
                            Label("Scan NFC Tag", systemImage: "wave.3.right")
                        }
                        .disabled(!app.isOnline || nfc.isBusy)
                    }
                } header: {
                    Text("Play with Friends")
                } footer: {
                    connectionFooter
                }

                Section {
                    Button {
                        showPractice = true
                    } label: {
                        Label("Practice with Bots", systemImage: "figure.run")
                    }
                    .disabled(app.busy)
                } header: {
                    Text("Practice")
                } footer: {
                    Text("Same rules and physics, without a network.")
                }

                Section("How to Play") {
                    Label("Two teams on one rope. Pull the knot past your goal line.",
                          systemImage: "arrow.left.and.right")
                    Label("Lift your end of the phone and flick it toward the TUG! arrow. Short and sharp, again and again — holding it at an angle does nothing.",
                          systemImage: "iphone.gen3.radiowaves.left.and.right")
                    Label("No room to swing? Swipe toward the arrow, tap the field, or press TUG!",
                          systemImage: "hand.draw")
                    Label("Rounds are played in landscape.", systemImage: "rotate.right")
                }
                .font(.subheadline)
            }
            .navigationTitle("Tug of War")
        }
        .sheet(isPresented: $showPractice) { PracticeView() }
        .alert("Can’t Join", isPresented: Binding(get: { app.errorMessage != nil },
                                                  set: { if !$0 { app.errorMessage = nil } })) {
            Button("OK") { app.errorMessage = nil }
        } message: {
            Text(app.errorMessage ?? "")
        }
        .alert("NFC", isPresented: Binding(get: { nfc.statusMessage != nil },
                                           set: { if !$0 { nfc.statusMessage = nil } })) {
            Button("OK") { nfc.statusMessage = nil }
        } message: {
            Text(nfc.statusMessage ?? "")
        }
    }

    private func joinTypedCode() {
        guard let code = typedCode else { return }
        Task { await app.join(code: code) }
    }

    @ViewBuilder
    private var connectionFooter: some View {
        switch app.online {
        case .connecting:
            Text("Connecting…")
        case .ready:
            Text("Signed in anonymously. A friend can also AirDrop you a room link, which opens straight into the room.")
        case .unavailable(let why):
            Label(why, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

/// Name and photo, stored on this phone.
struct ProfileSection: View {
    @Environment(AppModel.self) private var app
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        @Bindable var app = app
        Section {
            HStack(spacing: 16) {
                PlayerDotView(color: .accentColor, initials: app.profile.initials,
                              image: app.profile.photoImage, size: 56)
                TextField("Your Name", text: $app.profile.name)
                    .font(.title3)
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(app.profile.photo == nil ? "Choose Photo" : "Change Photo", systemImage: "photo")
            }
            if app.profile.photo != nil {
                Button("Remove Photo", role: .destructive) { app.profile.photo = nil }
            }
        } header: {
            Text("Player")
        } footer: {
            Text("Your dot shows your photo, or your initials when there is none.")
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    app.profile.photo = Profile.encode(image)
                }
                pickerItem = nil
            }
        }
    }
}

/// Start an offline round against bots.
struct PracticeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var bots = 3

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Bots: \(bots)", value: $bots, in: 1...9)
                } footer: {
                    Text("They are split between the two teams, so half of them pull with you.")
                }
            }
            .navigationTitle("Practice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        Task {
                            await app.startPractice(bots: bots)
                            dismiss()
                        }
                    }
                    .disabled(app.busy)
                }
            }
        }
    }
}

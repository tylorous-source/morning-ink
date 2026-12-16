import SwiftUI
import PhotosUI

/// The "Your account" part of Settings: sign in, name, picture, publisher mode, sign out.
struct AccountSection: View {
    @Environment(Account.self) private var account
    @Environment(\.palette) private var palette

    @State private var showSignIn = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var editingName = false
    @State private var newName = ""
    @State private var confirmDelete = false
    @State private var problem: String?

    var body: some View {
        Section {
            if let user = account.user {
                HStack(spacing: 14) {
                    Avatar(userID: user.id, name: user.name, hasPhoto: user.hasPhoto,
                           size: 54, version: account.photoVersion)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(user.name).font(.headline)
                        if let email = user.email {
                            Text(email).font(.footnote).foregroundStyle(palette.muted)
                        }
                        if user.isEditor {
                            Label("Editor", systemImage: "checkmark.seal.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)
                        }
                    }
                }
                .padding(.vertical, 4)

                PhotosPicker(selection: $pickedPhoto, matching: .images) {
                    Label("Change picture", systemImage: "person.crop.circle.badge.plus")
                }
                Button {
                    newName = user.name
                    editingName = true
                } label: {
                    Label("Change name", systemImage: "character.cursor.ibeam")
                }
                if account.canPublish {
                    Toggle(isOn: Binding(
                        get: { account.publisherMode },
                        set: { on in
                            if on {
                                Task {
                                    do { try await account.switchToPublisher() } catch { problem = error.localizedDescription }
                                }
                            } else {
                                account.setPublisherMode(false)
                            }
                        })) {
                        Label("Publisher mode", systemImage: "square.and.pencil")
                    }
                }
                Button {
                    Task { await account.signOut() }
                } label: {
                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                }
                if !user.isEditor {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete my account", systemImage: "trash")
                    }
                }
                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(.orange)
                }
            } else {
                Button {
                    showSignIn = true
                } label: {
                    Label("Sign in or create an account", systemImage: "person.crop.circle")
                }
            }
        } header: {
            Text("Your account")
        } footer: {
            if !account.isSignedIn {
                Text("You only need an account to like, report or write stories. You can always read without one.")
            }
        }
        .listRowBackground(palette.card)
        .sheet(isPresented: $showSignIn) { SignInView() }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let jpeg = PhotoPrep.jpeg(from: data, maxSide: 600) else {
                    problem = "That picture couldn't be used. Please try another one."
                    return
                }
                do {
                    try await account.uploadPhoto(jpeg)
                    problem = nil
                } catch {
                    problem = error.localizedDescription
                }
                pickedPhoto = nil
            }
        }
        .alert("Your name", isPresented: $editingName) {
            TextField("Name", text: $newName)
            Button("Save") {
                let name = newName
                Task {
                    do { try await account.rename(name) } catch { problem = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete my account", role: .destructive) {
                Task {
                    do { try await account.deleteAccount() } catch { problem = error.localizedDescription }
                }
            }
        } message: {
            Text("Your account, your stories and your likes are removed from the server. This can't be undone.")
        }
    }
}

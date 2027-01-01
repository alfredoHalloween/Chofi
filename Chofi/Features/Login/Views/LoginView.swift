//
//  LoginView.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import NetworkKit
import SwiftUI

/// Pantalla de inicio de sesión (SPEC 14). Al entrar, entrega la sesión a `SessionStore`.
struct LoginView: View {

    private enum Field {
        case username
        case hiddenPassword
        case visiblePassword
    }

    @Environment(SessionStore.self) private var sessionStore

    @State private var viewModel: LoginViewModel
    @State private var isPasswordVisible = false
    @FocusState private var focusedField: Field?

    init(dataManager: AuthDataManagerProtocol = AuthDataManager()) {
        _viewModel = State(initialValue: LoginViewModel(dataManager: dataManager))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                header
                VStack(alignment: .leading, spacing: 12) {
                    fields
                    if let message = viewModel.state.error {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                submitButton
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }

    /// Sigue ocupada después de entrar, para no aceptar otro envío durante la transición al listado.
    private var isBusy: Bool {
        viewModel.state.isLoading || viewModel.state.data != nil
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "cart")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Abarrotes Chofi")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 48)
    }

    @ViewBuilder
    private var fields: some View {
        @Bindable var viewModel = viewModel

        Group {
            TextField("Usuario", text: $viewModel.username)
                .textContentType(.username)
                .focused($focusedField, equals: .username)
                .submitLabel(.next)
                .onSubmit { focusedField = passwordFocus }
                .loginFieldStyle()

            HStack {
                passwordField
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(submit)
                visibilityButton
            }
            .loginFieldStyle()
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .disabled(isBusy)
    }

    /// Los dos campos existen siempre y solo se alterna cuál se ve: si se quitara uno con texto,
    /// se perdería el foco y iOS preguntaría si se guarda la contraseña.
    private var passwordField: some View {
        @Bindable var viewModel = viewModel

        return ZStack {
            SecureField("Contraseña", text: $viewModel.password)
                .focused($focusedField, equals: .hiddenPassword)
                .shown(!isPasswordVisible)
            TextField("Contraseña", text: $viewModel.password)
                .focused($focusedField, equals: .visiblePassword)
                .shown(isPasswordVisible)
        }
    }

    private var passwordFocus: Field {
        isPasswordVisible ? .visiblePassword : .hiddenPassword
    }

    private var visibilityButton: some View {
        Button {
            let wasFocused = focusedField == passwordFocus
            isPasswordVisible.toggle()
            if wasFocused { focusedField = passwordFocus }
        } label: {
            Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isPasswordVisible ? "Ocultar contraseña" : "Mostrar contraseña")
    }

    private var submitButton: some View {
        Button(action: submit) {
            // El texto se queda oculto para que el botón no cambie de tamaño.
            Text("Iniciar sesión")
                .opacity(isBusy ? 0 : 1)
                .overlay {
                    if isBusy { ProgressView() }
                }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!viewModel.canSubmit || isBusy)
    }

    private func submit() {
        Task {
            guard let session = await viewModel.login() else { return }
            sessionStore.start(session)
        }
    }
}

private extension View {
    /// Oculta la vista sin quitarla de la jerarquía.
    func shown(_ isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }

    func loginFieldStyle() -> some View {
        padding(12)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))
    }
}

// MARK: - Preview

#if DEBUG
/// Entra con cualquier usuario, sin tocar el servicio.
/// Con la contraseña "mala" responde el 401 del servicio.
private struct PreviewAuthDataManager: AuthDataManagerProtocol {
    func login(username: String, password: String) async throws -> Session {
        try await Task.sleep(for: .seconds(1))
        guard password != "mala" else {
            throw NetworkError.httpStatus(
                code: 401,
                data: Data(#"{"message": "Usuario o contraseña incorrectos"}"#.utf8)
            )
        }
        return .sample
    }

    func refresh(refreshToken: String) async throws -> Session { .sample }
}

#Preview {
    LoginView(dataManager: PreviewAuthDataManager())
        .environment(SessionStore.preview(session: nil))
        .preferredColorScheme(.dark)
}
#endif

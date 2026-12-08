import SwiftUI
import UIKit
import WebKit

/// Вход в Яндекс по device-коду.
///
/// Почему так: у OAuth-клиента Яндекс Музыки зарегистрирован свой Callback URL,
/// и любой другой `redirect_uri` Яндекс отклоняет — «redirect_uri не совпадает с
/// Callback URL, указанным при регистрации приложения». Device-код редирект не
/// использует вовсе: приложение получает короткий код, пользователь вводит его
/// на странице Яндекса, а приложение забирает токен опросом сервера.
struct LoginView: View {
    var onToken: (String) -> Void
    var onCancel: () -> Void

    @StateObject private var auth = DeviceAuth()

    var body: some View {
        NavigationStack {
            Group {
                switch auth.state {
                case .starting:
                    ProgressView("Получаю код…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .failed(let message):
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 40))
                            .foregroundStyle(.orange)
                        Text(message)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button("Попробовать снова") {
                            Task { await auth.start(force: true) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .waiting(let code):
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Text(code)
                                .font(.system(size: 28, weight: .bold, design: .monospaced))
                                .textSelection(.enabled)
                            Button {
                                UIPasteboard.general.string = code
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            if auth.isChecking {
                                ProgressView().controlSize(.small)
                            }
                        }
                        .padding(.top, 8)

                        Text("Скопируй код, войди в Яндексе ниже и вставь его на странице подтверждения.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)

                        DeviceWebView(url: DeviceAuth.verificationURL)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal, 10)
                            .padding(.bottom, 8)
                    }
                }
            }
            .navigationTitle("Вход в Яндекс")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { onCancel() }
                }
            }
            .task { await auth.start() }
            .onChange(of: auth.token) { _, token in
                if let token { onToken(token) }
            }
        }
    }
}

/// Показывает страницу входа; ничего не перехватывает.
struct DeviceWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let web = WKWebView(frame: .zero, configuration: config)
        web.allowsBackForwardNavigationGestures = true
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}
}

/// Device-flow авторизация Яндекса.
@MainActor
final class DeviceAuth: ObservableObject {
    enum State {
        case starting
        case waiting(code: String)
        case failed(String)
    }

    static let verificationURL = URL(string: "https://ya.ru/device")!

    @Published private(set) var state: State = .starting
    @Published private(set) var token: String?
    @Published private(set) var isChecking = false

    private let clientID = "23cabbbdc6cd418abb4b39c32c41195d"
    private let clientSecret = "53bc75238f0c4d08a118e51fe9203300"
    private var polling: Task<Void, Never>?
    private var running = false

    func start(force: Bool = false) async {
        if running && !force { return }
        running = true
        polling?.cancel()
        state = .starting
        token = nil

        do {
            let device = try await requestCode()
            state = .waiting(code: device.userCode)
            polling = Task { [weak self] in
                await self?.poll(deviceCode: device.deviceCode, interval: device.interval)
            }
        } catch {
            running = false
            state = .failed("Не удалось получить код. Проверь интернет и попробуй снова.")
        }
    }

    private struct DeviceCode {
        let deviceCode: String
        let userCode: String
        let interval: Int
    }

    private func requestCode() async throws -> DeviceCode {
        var request = URLRequest(url: URL(string: "https://oauth.yandex.ru/device/code")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25

        let deviceID = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        request.httpBody = form([
            "client_id": clientID,
            "client_secret": clientSecret,
            "device_id": deviceID,
            "device_name": "iPhone",
        ]).data(using: .utf8)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deviceCode = json["device_code"] as? String,
              let userCode = json["user_code"] as? String else {
            throw AuthError.badResponse
        }
        return DeviceCode(deviceCode: deviceCode,
                          userCode: userCode,
                          interval: (json["interval"] as? Int) ?? 5)
    }

    private func poll(deviceCode: String, interval: Int) async {
        let step = UInt64(max(interval, 3)) * 1_000_000_000
        for _ in 0..<120 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: step)
            if Task.isCancelled { return }

            isChecking = true
            let result = await requestToken(deviceCode: deviceCode)
            isChecking = false

            switch result {
            case .success(let value):
                token = value
                running = false
                return
            case .pending:
                continue
            case .expired:
                running = false
                state = .failed("Код устарел. Нажми «Попробовать снова».")
                return
            case .denied:
                running = false
                state = .failed("Вход отменён на странице Яндекса.")
                return
            case .failure:
                continue
            }
        }
        running = false
        state = .failed("Время ожидания истекло. Нажми «Попробовать снова».")
    }

    private enum TokenResult {
        case success(String)
        case pending
        case expired
        case denied
        case failure
    }

    private func requestToken(deviceCode: String) async -> TokenResult {
        var request = URLRequest(url: URL(string: "https://oauth.yandex.ru/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25
        request.httpBody = form([
            "grant_type": "device_code",
            "code": deviceCode,
            "client_id": clientID,
            "client_secret": clientSecret,
        ]).data(using: .utf8)

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure
        }
        if let access = json["access_token"] as? String, !access.isEmpty {
            return .success(access)
        }
        switch json["error"] as? String {
        case "authorization_pending": return .pending
        case "expired_token": return .expired
        case "access_denied": return .denied
        default: return .failure
        }
    }

    private func form(_ items: [String: String]) -> String {
        items.map { key, value in
            let encoded = value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
            return "\(key)=\(encoded)"
        }.joined(separator: "&")
    }
}

enum AuthError: Error {
    case badResponse
}

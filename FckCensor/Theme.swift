import SwiftUI

/// Оформление приложения: тёмная тема, градиенты, стеклянные карточки.
enum Theme {
    static let violet = Color(red: 0.53, green: 0.37, blue: 1.00)
    static let indigo = Color(red: 0.30, green: 0.24, blue: 0.90)
    static let pink   = Color(red: 1.00, green: 0.34, blue: 0.58)
    static let mint   = Color(red: 0.24, green: 0.87, blue: 0.62)
    static let sun    = Color(red: 1.00, green: 0.76, blue: 0.32)

    static let accent = violet
    static let page = Color(red: 0.055, green: 0.045, blue: 0.085)
    static let surface = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.10)

    static var brand: LinearGradient {
        LinearGradient(colors: [violet, pink],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var brandSoft: LinearGradient {
        LinearGradient(colors: [violet.opacity(0.30), pink.opacity(0.18)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Живой фон: медленно плывущие цветные пятна.
struct AuroraBackground: View {
    @State private var shift = false

    var body: some View {
        ZStack {
            Theme.page
            Circle().fill(Theme.violet.opacity(0.50))
                .frame(width: 330, height: 330)
                .blur(radius: 95)
                .offset(x: shift ? -95 : -40, y: shift ? -270 : -190)
            Circle().fill(Theme.pink.opacity(0.34))
                .frame(width: 290, height: 290)
                .blur(radius: 105)
                .offset(x: shift ? 115 : 55, y: shift ? 250 : 320)
            Circle().fill(Theme.indigo.opacity(0.42))
                .frame(width: 310, height: 310)
                .blur(radius: 110)
                .offset(x: shift ? 45 : -25, y: shift ? 70 : -30)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 9).repeatForever(autoreverses: true), value: shift)
        .onAppear { shift = true }
    }
}

/// Стеклянная карточка.
extension View {
    func glassCard(corner: CGFloat = 20) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(Theme.surface)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// Поле поиска в стиле приложения.
struct SearchField: View {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassCard(corner: 16)
    }
}

/// Переключатель-фильтр.
struct FilterChip: View {
    let title: String
    let icon: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "checkmark.circle.fill" : icon)
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .foregroundStyle(isOn ? Color.white : Color.secondary)
            .background {
                if isOn {
                    Capsule().fill(Theme.brand)
                } else {
                    Capsule().fill(Theme.surface)
                }
            }
            .overlay(Capsule().strokeBorder(isOn ? .clear : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Пляшущие полоски — признак играющего трека.
struct EqualizerBars: View {
    var active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active)) { context in
            let t = context.date.timeIntervalSince1970
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = (sin(t * 6 + Double(i) * 1.4) + 1) / 2
                    Capsule()
                        .fill(.white)
                        .frame(width: 3, height: active ? 4 + wave * 12 : 4)
                }
            }
            .frame(width: 16, height: 18)
        }
    }
}

/// Крупная карточка альбома для горизонтальной ленты.
struct AlbumCard: View {
    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverView(url: coverLink(album.cover, size: 400), size: 140, corner: 16)
                .shadow(color: Theme.violet.opacity(0.35), radius: 14, y: 8)
            Text(album.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(album.artistLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 140)
    }
}

/// Время в виде 3:07.
func mmss(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    return String(format: "%d:%02d", total / 60, total % 60)
}

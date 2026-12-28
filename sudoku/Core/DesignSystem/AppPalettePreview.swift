// AppPalettePreview.swift
// sudoku

import SwiftUI

/// 앱의 의미 기반 색상 토큰을 실제 표면 위에서 비교하기 위한 개발용 Preview.
/// 반투명 fill은 최종 색이 배경에 따라 달라지므로 cardSurface 위에 표시한다.
private struct AppPalettePreview: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                paletteSection("Surfaces") {
                    fillSwatch("background", color: AppPalette.background)
                    fillSwatch("cardSurface", color: AppPalette.cardSurface)
                    fillSwatch("controlSurface", color: AppPalette.controlSurface)
                }

                paletteSection("Accent fills") {
                    fillSwatch("relatedFill", color: AppPalette.relatedFill)
                    fillSwatch("selectionFill", color: AppPalette.selectionFill)
                }

                paletteSection("Game state fills") {
                    fillSwatch("sameNumberFill", color: AppPalette.sameNumberFill)
                    fillSwatch("errorFill", color: AppPalette.errorFill)
                    fillSwatch("hintEvidenceFill", color: AppPalette.hintEvidenceFill)
                    fillSwatch("hintTargetFill", color: AppPalette.hintTargetFill)
                }

                paletteSection("Foregrounds") {
                    foregroundSwatch("accent", color: AppPalette.accent)
                    foregroundSwatch("errorText", color: AppPalette.errorText)
                    foregroundSwatch("hintBorder", color: AppPalette.hintBorder)
                }

                paletteSection("Lines") {
                    lineSwatch("divider", color: AppPalette.divider, lineWidth: 1)
                    lineSwatch("gridLine", color: AppPalette.gridLine, lineWidth: 1)
                    lineSwatch("gridBoxLine", color: AppPalette.gridBoxLine, lineWidth: 3)
                }
            }
            .padding(AppStyle.screenPadding)
        }
        .background(AppPalette.background.ignoresSafeArea())
    }

    private func paletteSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
    }

    private func fillSwatch(_ name: String, color: Color) -> some View {
        paletteRow(name) {
            RoundedRectangle(cornerRadius: 8)
                .fill(AppPalette.cardSurface)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(color)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(AppPalette.divider, lineWidth: 0.5)
                }
        }
    }

    private func foregroundSwatch(_ name: String, color: Color) -> some View {
        paletteRow(name) {
            RoundedRectangle(cornerRadius: 8)
                .fill(AppPalette.cardSurface)
                .overlay {
                    Text(verbatim: "Aa")
                        .font(.headline)
                        .foregroundStyle(color)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(name == "hintBorder" ? color : AppPalette.divider, lineWidth: 2)
                }
        }
    }

    private func lineSwatch(_ name: String, color: Color, lineWidth: CGFloat) -> some View {
        paletteRow(name) {
            RoundedRectangle(cornerRadius: 8)
                .fill(AppPalette.cardSurface)
                .overlay {
                    Rectangle()
                        .fill(color)
                        .frame(height: lineWidth)
                        .padding(.horizontal, 8)
                }
        }
    }

    private func paletteRow<Sample: View>(
        _ name: String,
        @ViewBuilder sample: () -> Sample
    ) -> some View {
        HStack(spacing: 12) {
            sample()
                .frame(width: 88, height: 44)

            Text(name)
                .font(.body.monospaced())

            Spacer(minLength: 0)
        }
    }
}

#Preview("Palette · Light") {
    AppPalettePreview()
        .preferredColorScheme(.light)
}

#Preview("Palette · Dark") {
    AppPalettePreview()
        .preferredColorScheme(.dark)
}

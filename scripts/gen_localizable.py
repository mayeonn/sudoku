#!/usr/bin/env python3
"""Generate sudoku/Resources/Localizable.xcstrings from a compact table.

Single source of truth for 10-4 localization (ko/en/ja). Language is OS-owned
(approach C); this just fills the String Catalog. Run:

    python3 scripts/gen_localizable.py

Validate the table and checked-in generated catalog without writing:

    python3 scripts/gen_localizable.py --check

Each simple key maps to {en, ko, ja}. Plural keys map to {en:{one,other}, ...}.
Copy-review status and remaining human sign-off are documented in the localization requirement.
"""
import argparse
import json
import os
import re
import sys

OUT = os.path.join(os.path.dirname(__file__), "..", "sudoku", "Resources", "Localizable.xcstrings")

# Simple strings: key -> {lang: value}
SIMPLE = {}
# Plural strings: key -> {lang: {"one": v, "other": v}}
PLURAL = {}

# --- Tabs ---
SIMPLE["tab.home"] = {"en": "Home", "ko": "홈", "ja": "ホーム"}
SIMPLE["tab.records"] = {"en": "Records", "ko": "기록", "ja": "記録"}
SIMPLE["tab.settings"] = {"en": "Settings", "ko": "설정", "ja": "設定"}

# --- Common ---
SIMPLE["common.close"] = {"en": "Close", "ko": "닫기", "ja": "閉じる"}
SIMPLE["common.cancel"] = {"en": "Cancel", "ko": "취소", "ja": "キャンセル"}
SIMPLE["common.ok"] = {"en": "OK", "ko": "확인", "ja": "OK"}
SIMPLE["common.retry"] = {"en": "Retry", "ko": "다시 시도", "ja": "もう一度試す"}

# --- Difficulty ---
SIMPLE["difficulty.easy"] = {"en": "Easy", "ko": "쉬움", "ja": "やさしい"}
SIMPLE["difficulty.normal"] = {"en": "Normal", "ko": "보통", "ja": "ふつう"}
SIMPLE["difficulty.hard"] = {"en": "Hard", "ko": "어려움", "ja": "むずかしい"}

# --- Home ---
SIMPLE["home.highestScore"] = {"en": "Best Score", "ko": "최고 점수", "ja": "最高スコア"}
SIMPLE["home.highestScore.loadFailed"] = {"en": "–", "ko": "–", "ja": "–"}
SIMPLE["home.continue"] = {"en": "Continue", "ko": "이어하기", "ja": "つづきから"}
SIMPLE["home.continue.a11y %@ %@"] = {
    "en": "Continue, %1$@, elapsed time %2$@",
    "ko": "이어하기, %1$@, 진행 시간 %2$@",
    "ja": "つづきから、%1$@、経過時間%2$@",
}
SIMPLE["home.newGame"] = {"en": "New Game", "ko": "새 게임", "ja": "新しいゲーム"}
SIMPLE["home.difficulty.title"] = {"en": "Choose a difficulty", "ko": "난이도 선택", "ja": "難易度を選ぶ"}
SIMPLE["home.difficulty.subtitle"] = {
    "en": "Pick how challenging the next puzzle should be.",
    "ko": "다음 퍼즐의 난이도를 골라 주세요.",
    "ja": "次のパズルの難易度を選んでください。",
}
SIMPLE["home.preparingNewGame"] = {"en": "Preparing a new game", "ko": "새 게임 준비 중", "ja": "新しいゲームを準備中"}
SIMPLE["home.error.progressLoadFailed"] = {
    "en": "Couldn't load your saved game.",
    "ko": "저장된 게임을 불러오지 못했습니다.",
    "ja": "保存したゲームを読み込めませんでした。",
}
SIMPLE["home.error.newGameSaveFailed"] = {
    "en": "Couldn't save the new game. Please try again.",
    "ko": "새 게임을 저장하지 못했습니다. 다시 시도해 주세요.",
    "ja": "新しいゲームを保存できませんでした。もう一度お試しください。",
}
SIMPLE["home.error.newGameUnavailable"] = {
    "en": "No puzzle is available right now. Please try again shortly.",
    "ko": "지금은 사용할 수 있는 퍼즐이 없습니다. 잠시 후 다시 시도해 주세요.",
    "ja": "現在利用できるパズルがありません。しばらくしてからお試しください。",
}
SIMPLE["home.error.newGamePrepareFailed"] = {
    "en": "Couldn't prepare a new game. Please try again.",
    "ko": "새 게임을 준비하지 못했습니다. 다시 시도해 주세요.",
    "ja": "新しいゲームを準備できませんでした。もう一度お試しください。",
}

# --- Settings ---
SIMPLE["settings.title"] = {"en": "Settings", "ko": "설정", "ja": "設定"}
SIMPLE["settings.section.display"] = {"en": "Display", "ko": "화면", "ja": "表示"}
SIMPLE["settings.section.game"] = {"en": "Game", "ko": "게임", "ja": "ゲーム"}
SIMPLE["settings.section.feedback"] = {"en": "Feedback", "ko": "피드백", "ja": "フィードバック"}
SIMPLE["settings.section.information"] = {"en": "Information", "ko": "정보", "ja": "情報"}
SIMPLE["settings.theme"] = {"en": "Theme", "ko": "테마", "ja": "テーマ"}
SIMPLE["settings.theme.system"] = {"en": "System", "ko": "시스템", "ja": "システム"}
SIMPLE["settings.theme.light"] = {"en": "Light", "ko": "라이트", "ja": "ライト"}
SIMPLE["settings.theme.dark"] = {"en": "Dark", "ko": "다크", "ja": "ダーク"}
SIMPLE["settings.language"] = {"en": "Language", "ko": "언어", "ja": "言語"}
SIMPLE["settings.language.subtitle"] = {
    "en": "Change in iOS Settings",
    "ko": "iOS 설정에서 변경",
    "ja": "iOSの設定で変更",
}
SIMPLE["settings.mistakeLimit"] = {"en": "Mistake limit", "ko": "실수 제한", "ja": "ミス制限"}
SIMPLE["settings.mistakeLimit.subtitle"] = {
    "en": "End the game when you reach the mistake limit.",
    "ko": "실수가 너무 많으면 게임을 종료합니다.",
    "ja": "ミスが上限に達するとゲームを終了します。",
}
SIMPLE["settings.numberHighlight"] = {"en": "Highlight matching numbers", "ko": "같은 숫자 강조", "ja": "同じ数字を強調"}
SIMPLE["settings.numberHighlight.subtitle"] = {
    "en": "Highlight every cell containing the selected number.",
    "ko": "선택한 숫자와 같은 칸을 모두 강조합니다.",
    "ja": "選択した数字と同じ数字が入っているマスをすべて強調します。",
}
SIMPLE["settings.haptic"] = {"en": "Haptics", "ko": "햅틱", "ja": "触覚フィードバック"}
SIMPLE["settings.haptic.subtitle"] = {
    "en": "Get haptic feedback for actions and mistakes.",
    "ko": "동작과 실수에 진동으로 반응합니다.",
    "ja": "操作やミスの際に振動します。",
}
SIMPLE["settings.support"] = {"en": "Support", "ko": "고객 지원", "ja": "サポート"}
SIMPLE["settings.privacyPolicy"] = {"en": "Privacy Policy", "ko": "개인정보 처리방침", "ja": "プライバシーポリシー"}
SIMPLE["settings.appVersion"] = {"en": "App Version", "ko": "앱 버전", "ja": "アプリバージョン"}
SIMPLE["settings.discardProgress.title"] = {"en": "Discard current game?", "ko": "현재 게임을 버릴까요?", "ja": "現在のゲームを破棄しますか？"}
SIMPLE["settings.discardProgress.message"] = {
    "en": "Changing the mistake limit will discard your current game.",
    "ko": "실수 제한을 바꾸면 진행 중인 게임이 사라집니다.",
    "ja": "ミス制限を変更すると、進行中のゲームが削除されます。",
}
SIMPLE["settings.discardProgress.confirm"] = {"en": "Discard", "ko": "버리기", "ja": "破棄"}
SIMPLE["settings.error.title"] = {"en": "Something went wrong", "ko": "문제가 발생했습니다", "ja": "問題が発生しました"}
SIMPLE["settings.error.loadFailed"] = {
    "en": "Couldn't load your settings.",
    "ko": "설정을 불러오지 못했습니다.",
    "ja": "設定を読み込めませんでした。",
}
SIMPLE["settings.error.discardFailed"] = {
    "en": "Couldn't discard the current game. Please try again.",
    "ko": "현재 게임을 버리지 못했습니다. 다시 시도해 주세요.",
    "ja": "現在のゲームを破棄できませんでした。もう一度お試しください。",
}

# --- Game board (header / toolbar) ---
SIMPLE["game.header.score"] = {"en": "Score", "ko": "점수", "ja": "スコア"}
SIMPLE["game.header.mistakes"] = {"en": "Mistakes", "ko": "실수", "ja": "ミス"}
SIMPLE["game.header.time"] = {"en": "Time", "ko": "시간", "ja": "時間"}
SIMPLE["game.tool.undo"] = {"en": "Undo", "ko": "취소", "ja": "元に戻す"}
SIMPLE["game.tool.erase"] = {"en": "Erase", "ko": "지우기", "ja": "消す"}
SIMPLE["game.tool.pencil"] = {"en": "Notes", "ko": "연필", "ja": "メモ"}
SIMPLE["game.result.saveError"] = {
    "en": "Couldn't save the game result. Please try again.",
    "ko": "게임 결과를 저장하지 못했습니다. 다시 시도해 주세요.",
    "ja": "ゲーム結果を保存できませんでした。もう一度お試しください。",
}
SIMPLE["game.save.warning"] = {
    "en": "Couldn't save your progress. Check your available storage.",
    "ko": "진행을 저장하지 못했습니다. 저장 공간을 확인해 주세요.",
    "ja": "進行状況を保存できませんでした。空き容量を確認してください。",
}
SIMPLE["game.exitSaveFailed.title"] = {
    "en": "Couldn't Save Progress",
    "ko": "진행을 저장하지 못했습니다",
    "ja": "進行状況を保存できませんでした",
}
SIMPLE["game.exitSaveFailed.message"] = {
    "en": "If you close now, progress since your last save will be lost.",
    "ko": "지금 닫으면 마지막으로 저장된 이후의 진행이 사라집니다.",
    "ja": "今閉じると、最後に保存した後の進行状況が失われます。",
}
SIMPLE["game.exitSaveFailed.discard"] = {
    "en": "Close Without Saving",
    "ko": "저장하지 않고 닫기",
    "ja": "保存せずに閉じる",
}

# --- Game result screen ---
SIMPLE["score.value %lld"] = {"en": "%lld pts", "ko": "%lld점", "ja": "%lld点"}
SIMPLE["result.difficulty"] = {"en": "Difficulty", "ko": "난이도", "ja": "難易度"}
SIMPLE["result.time"] = {"en": "Time", "ko": "시간", "ja": "時間"}
SIMPLE["result.mistakes"] = {"en": "Mistakes", "ko": "실수", "ja": "ミス"}
SIMPLE["result.hints"] = {"en": "Hints", "ko": "힌트", "ja": "ヒント"}
SIMPLE["result.newBest"] = {"en": "New best score!", "ko": "새 최고 기록!", "ja": "自己ベスト更新！"}
SIMPLE["result.newBest.a11y"] = {
    "en": "New best score for this difficulty",
    "ko": "이 난이도의 새 최고 기록",
    "ja": "この難易度の自己ベストを更新しました",
}
SIMPLE["result.bestTime"] = {"en": "Fastest time!", "ko": "최단 시간 기록!", "ja": "最速タイム更新！"}
SIMPLE["result.bestTime.a11y"] = {
    "en": "Fastest time for this difficulty",
    "ko": "이 난이도의 최단 시간 기록",
    "ja": "この難易度の最速タイムを更新しました",
}
SIMPLE["result.noMistakes"] = {"en": "Flawless!", "ko": "완벽해요!", "ja": "パーフェクト！"}
SIMPLE["result.noMistakes.a11y"] = {
    "en": "Completed with no mistakes",
    "ko": "실수 없이 완료",
    "ja": "ミスなしでクリア",
}
SIMPLE["result.noHints"] = {"en": "Solo clear!", "ko": "스스로 해결!", "ja": "自力クリア！"}
SIMPLE["result.noHints.a11y"] = {
    "en": "Completed without hints",
    "ko": "힌트 없이 완료",
    "ja": "ヒントなしでクリア",
}
SIMPLE["result.goHome"] = {"en": "Back to Home", "ko": "홈으로", "ja": "ホームに戻る"}
SIMPLE["result.newGame"] = {"en": "New Game", "ko": "새 게임", "ja": "新しいゲーム"}
SIMPLE["result.title.completed"] = {"en": "Puzzle solved!", "ko": "퍼즐 완성!", "ja": "パズル完成！"}
SIMPLE["result.title.failed"] = {"en": "Game over", "ko": "게임 종료", "ja": "ゲーム終了"}
SIMPLE["result.message.completed"] = {
    "en": "Nicely done. Ready for the next one?",
    "ko": "잘하셨어요. 다음 판도 도전해 볼까요?",
    "ja": "お見事です。次も挑戦しますか？",
}
SIMPLE["result.message.failed.generic"] = {
    "en": "This game has ended.",
    "ko": "이번 게임이 종료되었습니다.",
    "ja": "このゲームは終了しました。",
}

# --- Bank setup errors ---
SIMPLE["bank.error.loadFailed"] = {
    "en": "Couldn't load the puzzle data.",
    "ko": "퍼즐 데이터를 불러오지 못했습니다.",
    "ja": "パズルデータを読み込めませんでした。",
}
SIMPLE["bank.error.setupFailed"] = {
    "en": "Couldn't set up the puzzles. Please try again.",
    "ko": "퍼즐을 준비하지 못했습니다. 다시 시도해 주세요.",
    "ja": "パズルを準備できませんでした。もう一度お試しください。",
}

# --- Storage ---
SIMPLE["storage.userData.unavailable.title"] = {
    "en": "Can't Open Saved Data",
    "ko": "저장된 데이터를 열 수 없습니다",
    "ja": "保存データを開けません",
}
SIMPLE["storage.userData.unavailable.message"] = {
    "en": "Your games and records haven't been deleted. Free up storage on your iPhone or restart the app, then try again.",
    "ko": "진행 중인 게임과 기록은 삭제되지 않았습니다. iPhone 저장 공간을 확보하거나 앱을 다시 실행한 뒤 다시 시도해 주세요.",
    "ja": "ゲームの進行状況と記録は削除されていません。iPhoneの空き容量を確保するか、アプリを再起動してからもう一度お試しください。",
}

# --- Records ---
SIMPLE["records.title"] = {"en": "My Records", "ko": "내 기록", "ja": "記録"}
SIMPLE["records.difficulty"] = {"en": "Difficulty", "ko": "난이도", "ja": "難易度"}
SIMPLE["records.loading"] = {"en": "Loading records", "ko": "기록 불러오는 중", "ja": "記録を読み込み中"}
SIMPLE["records.loadFailed"] = {"en": "Couldn't load records", "ko": "기록을 불러올 수 없습니다", "ja": "記録を読み込めません"}
SIMPLE["records.retry"] = {"en": "Retry", "ko": "다시 시도", "ja": "もう一度試す"}
SIMPLE["records.loadError"] = {
    "en": "Couldn't load your records.",
    "ko": "기록을 불러오지 못했습니다.",
    "ja": "記録を読み込めませんでした。",
}
SIMPLE["records.statistics.title"] = {"en": "Statistics", "ko": "전체 기록", "ja": "全記録"}
SIMPLE["records.statistics.subtitle"] = {"en": "All time", "ko": "누적", "ja": "累計"}
SIMPLE["records.statistics.averageScore"] = {"en": "Average score", "ko": "평균 점수", "ja": "平均スコア"}
SIMPLE["records.statistics.highestScore"] = {"en": "Best score", "ko": "최고 점수", "ja": "最高スコア"}
SIMPLE["records.statistics.averageTime"] = {"en": "Average time", "ko": "평균 시간", "ja": "平均時間"}
SIMPLE["records.statistics.fastestTime"] = {"en": "Best time", "ko": "최고 시간", "ja": "最速時間"}
SIMPLE["records.statistics.completedGames"] = {"en": "Games completed", "ko": "완료한 게임", "ja": "クリア数"}
SIMPLE["records.weekly.title"] = {"en": "This week", "ko": "이번 주 게임", "ja": "今週の記録"}
SIMPLE["records.weekly.empty.title"] = {
    "en": "No records yet this week",
    "ko": "이번 주 기록이 아직 없어요",
    "ja": "今週の記録はまだありません",
}
SIMPLE["records.weekly.empty.subtitle"] = {
    "en": "Finish a game and your score and time will show up here.",
    "ko": "게임을 완료하면 점수와 시간이 여기에 표시됩니다.",
    "ja": "ゲームを完了すると、スコアと時間がここに表示されます。",
}
SIMPLE["records.weekly.score"] = {"en": "Score", "ko": "점수", "ja": "スコア"}
SIMPLE["records.weekly.scoreUnit"] = {"en": "pts", "ko": "점", "ja": "点"}
SIMPLE["records.weekly.playTime"] = {"en": "Solve time", "ko": "플레이 시간", "ja": "プレイ時間"}

# --- Plural keys (English one/other; ko/ja use a single 'other' form) ---
# %lld renders as %1$lld-driven variations. The arg index is 1 for these single-arg keys.
PLURAL["records.statistics.completionCount %lld"] = {
    "en": {"one": "%lld game", "other": "%lld games"},
    "ko": {"other": "%lld판"},
    "ja": {"other": "%lld問"},
}
PLURAL["records.weekly.count %lld"] = {
    "en": {"one": "%lld game", "other": "%lld games"},
    "ko": {"other": "%lld개"},
    "ja": {"other": "%lld問"},
}
PLURAL["records.weekly.mistakes %lld"] = {
    "en": {"one": "%lld mistake", "other": "%lld mistakes"},
    "ko": {"other": "실수 %lld"},
    "ja": {"other": "ミス %lld"},
}
PLURAL["records.weekly.hints %lld"] = {
    "en": {"one": "%lld hint", "other": "%lld hints"},
    "ko": {"other": "힌트 %lld"},
    "ja": {"other": "ヒント %lld"},
}
PLURAL["game.tool.hint %lld"] = {
    # Toolbar label: "Hint" with remaining-count badge. English keeps the noun singular as a label.
    "en": {"one": "Hint %lld", "other": "Hint %lld"},
    "ko": {"other": "힌트 %lld"},
    "ja": {"other": "ヒント %lld"},
}
PLURAL["result.message.failed.limit %lld"] = {
    "en": {
        "one": "You reached the limit after %lld mistake.",
        "other": "You reached the limit after %lld mistakes.",
    },
    "ko": {"other": "실수 %lld회 제한에 도달했습니다."},
    "ja": {"other": "ミス%lld回の上限に達しました。"},
}

# --- Hint: technique titles ---
SIMPLE["hint.technique.nakedSingle.title"] = {"en": "Naked Single", "ko": "단일 후보 (Naked Single)", "ja": "裸のシングル（Naked Single）"}
SIMPLE["hint.technique.hiddenSingle.title"] = {"en": "Hidden Single", "ko": "숨은 단일 후보 (Hidden Single)", "ja": "隠れシングル（Hidden Single）"}
SIMPLE["hint.technique.nakedPair.title"] = {"en": "Naked Pair", "ko": "단일 후보 쌍 (Naked Pair)", "ja": "裸のペア（Naked Pair）"}
SIMPLE["hint.technique.hiddenPair.title"] = {"en": "Hidden Pair", "ko": "숨은 후보 쌍 (Hidden Pair)", "ja": "隠れペア（Hidden Pair）"}
SIMPLE["hint.technique.pointingPair.title"] = {"en": "Pointing Pair", "ko": "가리키는 쌍 (Pointing Pair)", "ja": "ポインティングペア（Pointing Pair）"}
SIMPLE["hint.technique.boxLineReduction.title"] = {"en": "Box-Line Reduction", "ko": "박스-라인 축소 (Box-Line Reduction)", "ja": "ボックスライン法（Box-Line Reduction）"}
SIMPLE["hint.technique.xWing.title"] = {"en": "X-Wing", "ko": "X-Wing", "ja": "X-Wing"}
SIMPLE["hint.technique.swordfish.title"] = {"en": "Swordfish", "ko": "Swordfish", "ja": "ソードフィッシュ（Swordfish）"}

# --- Hint: technique principles (page 1) ---
SIMPLE["hint.technique.nakedSingle.principle"] = {
    "en": "A Naked Single occurs when a cell has only one candidate left. The numbers already placed in its row, column, and box rule out every other possibility.",
    "ko": "한 칸에 들어갈 수 있는 숫자가 하나뿐일 때입니다. 같은 줄과 박스에 이미 놓인 숫자를 모두 지우면 후보가 하나만 남습니다.",
    "ja": "あるマスの候補が一つだけ残っている状態です。同じ行・列・ブロックにすでに入っている数字を候補から除くと、そのマスに入る数字が確定します。",
}
SIMPLE["hint.technique.hiddenSingle.principle"] = {
    "en": "A Hidden Single occurs when a number can go in only one cell within a row, column, or box. Even if that cell has other candidates, the number has no other possible position.",
    "ko": "한 줄이나 박스 안에서 어떤 숫자가 들어갈 수 있는 칸이 하나뿐일 때입니다. 그 칸에 다른 후보가 남아 있어도 그 숫자는 거기밖에 갈 곳이 없습니다.",
    "ja": "ある行・列・ブロックの中で、特定の数字を入れられるマスが一つしかない状態です。そのマスにほかの候補が残っていても、その数字はそこに入ると確定します。",
}
SIMPLE["hint.technique.nakedPair.principle"] = {
    "en": "A Naked Pair occurs when two cells in the same row, column, or box have exactly the same two candidates. Those numbers must occupy the two cells, so they can be removed from every other cell in that row, column, or box.",
    "ko": "같은 줄이나 박스의 두 칸이 똑같은 두 후보만 가질 때입니다. 두 숫자는 그 두 칸을 나눠 차지하므로, 같은 줄의 다른 칸에서는 두 숫자를 지울 수 있습니다.",
    "ja": "同じ行・列・ブロックに、まったく同じ二つの候補だけを持つマスが二つある状態です。その二つの数字は必ずこの二マスに入るため、同じ行・列・ブロックのほかのマスから候補を消せます。",
}
SIMPLE["hint.technique.hiddenPair.principle"] = {
    "en": "A Hidden Pair occurs when two numbers can appear only in the same two cells of a row, column, or box. Those cells must contain the pair, so all their other candidates can be removed.",
    "ko": "한 줄이나 박스에서 두 숫자가 같은 두 칸에만 들어갈 수 있을 때입니다. 그 두 칸은 두 숫자가 차지하므로, 두 칸에 남은 다른 후보를 지울 수 있습니다.",
    "ja": "同じ行・列・ブロックで、二つの数字を入れられる場所が同じ二マスに限られている状態です。その二マスには必ずこの二つの数字が入るため、両方のマスからほかの候補を消せます。",
}
SIMPLE["hint.technique.pointingPair.principle"] = {
    "en": "A Pointing Pair occurs when all candidates for a number within a box lie in the same row or column. The number must appear where the box intersects that line, so it can be removed from the rest of the line outside the box.",
    "ko": "한 박스 안에서 어떤 숫자의 후보가 같은 행(또는 열)에만 모여 있을 때입니다. 그 숫자는 박스 안 그 줄에 들어가므로, 같은 줄의 박스 밖 칸에서는 지울 수 있습니다.",
    "ja": "あるブロックで、特定の数字の候補が同じ行または列に限られている状態です。その数字はブロックとその行・列が交わる位置に入るため、同じ行・列にあるブロック外のマスから候補を消せます。",
}
SIMPLE["hint.technique.boxLineReduction.principle"] = {
    "en": "Box-Line Reduction applies when all candidates for a number in a row or column lie within one box. The number must appear where that line intersects the box, so it can be removed from the box's other cells.",
    "ko": "한 행(또는 열)에서 어떤 숫자의 후보가 한 박스 안에만 모여 있을 때입니다. 그 숫자는 그 줄에 들어가야 하므로, 같은 박스의 다른 줄 칸에서는 지울 수 있습니다.",
    "ja": "ある行または列で、特定の数字の候補が一つのブロック内に限られている状態です。その数字は行・列とブロックが交わる位置に入るため、同じブロックにあるほかの行・列のマスから候補を消せます。",
}
SIMPLE["hint.technique.xWing.principle"] = {
    "en": "An X-Wing occurs when a number is a candidate in the same two columns of two different rows. The number must occupy one of those columns in each row, so it can be removed from those columns in every other row.",
    "ko": "어떤 숫자가 두 행에서 각각 같은 두 열에만 후보로 남을 때입니다. 두 행은 그 두 열을 엇갈려 나눠 쓰므로, 두 열의 다른 행 칸에서는 그 숫자를 지울 수 있습니다.",
    "ja": "特定の数字の候補が、二つの行で同じ二つの列に限られている状態です。その数字は二つの行のそれぞれで二列のどちらかに入るため、その二列にあるほかの行のマスから候補を消せます。",
}
SIMPLE["hint.technique.swordfish.principle"] = {
    "en": "Swordfish extends X-Wing to three rows and three columns. If a number's candidates in three rows are limited to the same three columns, the number can be removed from those columns in every other row.",
    "ko": "X-Wing을 세 줄로 확장한 기법입니다. 어떤 숫자의 후보가 세 행에서 같은 세 열 안에만 남으면, 그 세 열의 다른 행 칸에서는 그 숫자를 지울 수 있습니다.",
    "ja": "X-Wingを三つの行と三つの列に拡張した手筋です。特定の数字の候補が三つの行で同じ三つの列に限られているとき、その三列にあるほかの行のマスから候補を消せます。",
}

# --- Hint: house / cell names (1-based int args) ---
SIMPLE["hint.house.row %lld"] = {"en": "row %1$lld", "ko": "%1$lld행", "ja": "%1$lld行"}
SIMPLE["hint.house.column %lld"] = {"en": "column %1$lld", "ko": "%1$lld열", "ja": "%1$lld列"}
SIMPLE["hint.house.box %lld %lld %lld %lld"] = {
    "en": "the box at rows %1$lld-%2$lld, columns %3$lld-%4$lld",
    "ko": "%1$lld~%2$lld행 × %3$lld~%4$lld열 박스",
    "ja": "%1$lld〜%2$lld行、%3$lld〜%4$lld列のブロック",
}
SIMPLE["hint.cell.name %lld %lld"] = {
    "en": "R%1$lldC%2$lld",
    "ko": "%1$lld행 %2$lld열",
    "ja": "%1$lld行%2$lld列",
}
PLURAL["hint.cells.more %@ %lld"] = {
    "en": {"one": "%1$@ and %2$lld more cell", "other": "%1$@ and %2$lld more cells"},
    "ko": {"other": "%1$@ 외 %2$lld칸"},
    "ja": {"other": "%1$@、ほか%2$lldマス"},
}

# --- Hint: Naked Single evidence ---
# clause = house + numbers fragment (verb supplied by the per-count frame).
SIMPLE["hint.nakedSingle.clause %@ %@"] = {
    "en": "%1$@ already has %2$@",
    "ko": "%1$@에 이미 %2$@이(가)",
    "ja": "%1$@の%2$@",
}
# frames supply count-specific flow and the closing verb/word order.
SIMPLE["hint.nakedSingle.frame.1 %@"] = {"en": "%1$@", "ko": "%1$@ 있습니다", "ja": "%1$@が候補を除きます"}
SIMPLE["hint.nakedSingle.frame.2 %@ %@"] = {
    "en": "%1$@ and %2$@",
    "ko": "%1$@ 있고, %2$@ 있습니다",
    "ja": "%1$@と%2$@が候補を除きます",
}
SIMPLE["hint.nakedSingle.frame.3 %@ %@ %@"] = {
    "en": "%1$@, %2$@, and %3$@",
    "ko": "%1$@ 있고, %2$@ 있으며, %3$@ 있습니다",
    "ja": "%1$@、%2$@、%3$@が候補を除きます",
}
SIMPLE["hint.nakedSingle.frame.many %@"] = {"en": "%1$@", "ko": "%1$@ 있습니다", "ja": "%1$@が候補を除きます"}
SIMPLE["hint.nakedSingle.onlyFit %@ %lld"] = {
    "en": "%2$lld is the only number that fits %1$@.",
    "ko": "%1$@에 들어갈 수 있는 숫자는 %2$lld뿐입니다.",
    "ja": "%1$@に入る数字は%2$lldだけです。",
}
SIMPLE["hint.nakedSingle.conclusion %@ %@ %lld %lld"] = {
    "en": "%1$@. Those %3$lld candidates are ruled out at %2$@, leaving only %4$lld.",
    "ko": "%1$@. %2$@에서 이 %3$lld개를 지우면 후보는 %4$lld 하나만 남습니다.",
    "ja": "%1$@。そのため、%2$@では%3$lld個の数字が候補から外れ、%4$lldだけが残ります。",
}

# --- Hint: Hidden Single evidence ---
SIMPLE["hint.hiddenSingle.opening %@ %lld"] = {
    "en": "Look at the possible positions for %2$lld in %1$@.",
    "ko": "%1$@에서 %2$lld이(가) 들어갈 수 있는 칸을 봅니다.",
    "ja": "%1$@で%2$lldを入れられるマスを確認します。",
}
SIMPLE["hint.hiddenSingle.allBlocked %@ %@"] = {
    "en": "%1$@ Every other cell is ruled out, leaving %2$@ as the only option.",
    "ko": "%1$@ 다른 칸은 모두 막혀 있어 %2$@만 남습니다.",
    "ja": "%1$@ほかのマスには入れられないため、%2$@だけが残ります。",
}
# clause = blocker + value + blocked-cells fragment.
SIMPLE["hint.hiddenSingle.clause %@ %lld %@"] = {
    "en": "the %2$lld at %1$@ means %2$lld cannot go in %3$@",
    "ko": "%1$@의 %2$lld이(가) %3$@을(를) 막습니다",
    "ja": "%1$@の%2$lldにより、%3$@には%2$lldを入れられません",
}
SIMPLE["hint.hiddenSingle.frame.1 %@"] = {"en": "%1$@.", "ko": "%1$@.", "ja": "%1$@。"}
SIMPLE["hint.hiddenSingle.frame.2 %@ %@"] = {
    "en": "%1$@ and %2$@.",
    "ko": "%1$@, %2$@.",
    "ja": "%1$@、%2$@。",
}
SIMPLE["hint.hiddenSingle.frame.3 %@ %@ %@"] = {
    "en": "%1$@, %2$@, and %3$@.",
    "ko": "%1$@, %2$@, %3$@.",
    "ja": "%1$@、%2$@、%3$@。",
}
SIMPLE["hint.hiddenSingle.frame.many %@"] = {"en": "%1$@.", "ko": "%1$@.", "ja": "%1$@。"}
SIMPLE["hint.hiddenSingle.conclusion %@ %@ %@"] = {
    "en": "%1$@ %2$@ That leaves %3$@ as the only possible cell.",
    "ko": "%1$@ %2$@ 그래서 %3$@만 남습니다.",
    "ja": "%1$@%2$@したがって、%3$@だけが残ります。",
}

# --- Hint: Naked / Hidden Pair evidence ---
SIMPLE["hint.nakedPair.evidence %@ %@ %@ %@"] = {
    "en": "In %1$@, %2$@ have only %3$@ as candidates. Those numbers must fill the two cells, so %3$@ can be removed from every other cell in %4$@.",
    "ko": "%1$@의 %2$@은(는) 후보가 %3$@뿐입니다. 두 숫자가 이 두 칸을 나눠 차지하므로 %4$@의 다른 칸에서는 %3$@을(를) 지울 수 있습니다.",
    "ja": "%1$@では、%2$@の候補が%3$@の二つだけです。この二つの数字は必ずこの二マスに入るため、%4$@のほかのマスから%3$@を候補から消せます。",
}
SIMPLE["hint.hiddenPair.evidence %@ %@ %@"] = {
    "en": "In %1$@, %2$@ can appear only in %3$@. Those two cells must contain the pair, so all their other candidates can be removed.",
    "ko": "%1$@에서 %2$@이(가) 들어갈 수 있는 칸은 %3$@뿐입니다. 이 두 칸은 두 숫자가 차지하므로 두 칸에 남은 다른 후보를 지울 수 있습니다.",
    "ja": "%1$@では、%2$@を入れられるのは%3$@だけです。この二つの数字は必ずこの二マスに入るため、両方のマスからほかの候補を消せます。",
}

# --- Hint: Pointing Pair / Box-Line Reduction evidence ---
SIMPLE["hint.lineBox.evidence %@ %lld %@ %@"] = {
    "en": "In %1$@, the only cells that can contain %2$lld are %3$@, and they all lie in %4$@. Therefore, %2$lld must appear where %1$@ and %4$@ intersect, so it can be removed from every other cell in %4$@.",
    "ko": "%1$@에서 %2$lld이(가) 들어갈 수 있는 칸은 %3$@뿐이고, 모두 %4$@에 걸쳐 있습니다. 그래서 %2$lld은(는) 그 겹치는 줄에 들어가고, %4$@의 나머지 칸에서는 %2$lld을(를) 지울 수 있습니다.",
    "ja": "%1$@では、%2$lldを入れられるのは%3$@だけで、それらはすべて%4$@にあります。したがって、%2$lldは%1$@と%4$@が交わる位置に入るため、%4$@のほかのマスでは候補の%2$lldを消せます。",
}

# --- Hint: X-Wing / Swordfish evidence ---
SIMPLE["hint.fish.evidence %lld %@ %@ %@"] = {
    "en": "Across %2$@, the only cells that can contain %1$lld are %3$@, all within %4$@. This locks %1$lld into those intersections, so it can be removed from every other cell in %4$@.",
    "ko": "%1$lld이(가) 후보로 남은 칸은 %2$@에서 %3$@뿐이고, 모두 %4$@ 안에 있습니다. 각 줄이 그 열들을 엇갈려 나눠 쓰므로 %4$@의 다른 칸에서는 %1$lld을(를) 지울 수 있습니다.",
    "ja": "%2$@では、%1$lldの候補が%3$@に限られ、すべて%4$@にあります。%2$@のそれぞれで%1$lldは%4$@のいずれかに入るため、%4$@のほかのマスでは候補の%1$lldを消せます。",
}

# --- Hint: prerequisites preserved from earlier applied eliminations ---
SIMPLE["hint.prerequisite.item %@ %@"] = {
    "en": "%1$@: %2$@",
    "ko": "%1$@: %2$@",
    "ja": "%1$@: %2$@",
}
SIMPLE["hint.prerequisite.context %@ %@"] = {
    "en": "This step uses an earlier applied deduction (%1$@). %2$@",
    "ko": "이 단계는 앞서 적용한 논리(%1$@)를 전제로 합니다. %2$@",
    "ja": "この手順は、先に適用した論理（%1$@）を前提にしています。%2$@",
}

# --- Hint: reveal / placement conclusions ---
SIMPLE["hint.reveal.title"] = {"en": "Reveal One Cell", "ko": "정답 한 칸 공개", "ja": "1マスの答えを表示"}
SIMPLE["hint.reveal.principle"] = {
    "en": "The techniques supported by this app cannot determine the next cell from the current board, so one cell will be revealed from the solution instead. You may also want to check whether any number you entered is incorrect.",
    "ko": "지금 보드에서는 이 앱이 다루는 논리 기법으로 다음 칸을 확정할 수 없습니다. 대신 정답에서 한 칸을 공개합니다. 이미 채운 숫자 중 틀린 것이 있는지도 함께 확인해 보세요.",
    "ja": "現在の盤面では、このアプリが対応している解法だけでは次のマスを確定できません。代わりに正解を1マス表示します。すでに入れた数字に間違いがないかも確認してください。",
}
SIMPLE["hint.reveal.conclusion %@ %lld"] = {
    "en": "The answer at %1$@ is %2$lld.",
    "ko": "%1$@의 정답은 %2$lld입니다.",
    "ja": "%1$@の答えは%2$lldです。",
}
SIMPLE["hint.placement.conclusion %@ %lld"] = {
    "en": "You can place %2$lld at %1$@.",
    "ko": "%1$@에 %2$lld를 넣을 수 있습니다.",
    "ja": "%1$@に%2$lldを入れられます。",
}

# --- Hint: elimination conclusion ---
SIMPLE["hint.elimination.focusOnly %@"] = {
    "en": "You can remove %1$@ from the highlighted cells' candidates. This only eliminates candidates; it does not fill any cells.",
    "ko": "강조된 칸의 후보에서 %1$@을(를) 지울 수 있습니다. 값이 바로 확정되는 것은 아니고 후보만 줄어듭니다.",
    "ja": "強調されたマスの候補から%1$@を消せます。数字はまだ確定せず、候補だけが減ります。",
}
SIMPLE["hint.elimination.clause %@ %@"] = {
    "en": "%2$@ from %1$@",
    "ko": "%1$@에서 %2$@",
    "ja": "%1$@から%2$@",
}
SIMPLE["hint.elimination.frame.1 %@"] = {"en": "%1$@", "ko": "%1$@", "ja": "%1$@"}
SIMPLE["hint.elimination.frame.2 %@ %@"] = {
    "en": "%1$@; %2$@",
    "ko": "%1$@, %2$@",
    "ja": "%1$@、%2$@",
}
SIMPLE["hint.elimination.frame.3 %@ %@ %@"] = {
    "en": "%1$@; %2$@; %3$@",
    "ko": "%1$@, %2$@, %3$@",
    "ja": "%1$@、%2$@、%3$@",
}
SIMPLE["hint.elimination.frame.many %@"] = {"en": "%1$@", "ko": "%1$@", "ja": "%1$@"}
SIMPLE["hint.elimination.conclusion %@"] = {
    "en": "You can remove %1$@. This only eliminates candidates; it does not fill any cells.",
    "ko": "%1$@을(를) 후보에서 지울 수 있습니다. 값이 바로 확정되는 것은 아니고 후보만 줄어듭니다.",
    "ja": "%1$@を候補から消せます。数字はまだ確定せず、候補だけが減ります。",
}

# --- Hint: apply notes / action labels ---
SIMPLE["hint.apply.eliminate"] = {
    "en": "Apply removes those candidates. Cells with no notes are filled with their candidates first.",
    "ko": "적용하면 해당 후보를 지웁니다. 메모가 없는 칸은 유효 후보를 먼저 채운 뒤 지웁니다.",
    "ja": "適用するとその候補を消します。メモがないマスは有効な候補を先に入れてから消します。",
}
SIMPLE["hint.apply.place"] = {
    "en": "Apply fills in that number.",
    "ko": "적용하면 해당 칸에 숫자를 채웁니다.",
    "ja": "適用すると、そのマスに数字を入れます。",
}
SIMPLE["hint.apply.unavailable"] = {
    "en": "There are no matching notes to remove, so this hint cannot be applied. Check the highlighted cells instead.",
    "ko": "지울 메모가 없어 적용할 것이 없습니다. 강조된 칸을 직접 확인해 보세요.",
    "ja": "消せるメモがないため、適用できません。強調されたマスを確認してください。",
}
SIMPLE["hint.action.next"] = {"en": "Next", "ko": "다음", "ja": "次へ"}
SIMPLE["hint.action.back"] = {"en": "Back", "ko": "이전", "ja": "戻る"}
SIMPLE["hint.action.apply"] = {"en": "Apply", "ko": "적용", "ja": "適用"}

# --- Hint: unavailable 토스트 (5-2) ---
# 오답의 존재·위치를 지목하지 않는 중립 문안. "차감되지 않았다"를 명시한다.
SIMPLE["hint.unavailable.toast"] = {
    "en": "No hint available right now. Your hint wasn't used.",
    "ko": "지금은 힌트를 제공할 수 없어요. 힌트는 차감되지 않았어요.",
    "ja": "今はヒントを表示できません。ヒントは消費されていません。",
}


LANGS = ["en", "ko", "ja"]
PLURAL_CATEGORIES = ["zero", "one", "two", "few", "many", "other"]


def string_unit(value):
    return {"state": "translated", "value": value}


def simple_localization(value):
    return {"stringUnit": string_unit(value)}


def plural_localization(forms):
    # forms: {"one": v, "other": v, ...}; always include "other".
    variations = {}
    for cat in PLURAL_CATEGORIES:
        if cat in forms:
            variations[cat] = simple_localization(forms[cat])
    return {"variations": {"plural": variations}}


def build():
    strings = {}
    for key, langs in SIMPLE.items():
        localizations = {lang: simple_localization(langs[lang]) for lang in LANGS}
        strings[key] = {"localizations": localizations}
    for key, langs in PLURAL.items():
        localizations = {lang: plural_localization(langs[lang]) for lang in LANGS}
        strings[key] = {"localizations": localizations}
    return {
        "sourceLanguage": "en",
        "strings": strings,
        "version": "1.0",
    }


FORMAT_SPECIFIER = re.compile(r"%(?:(\d+)\$)?(@|lld)")


def placeholder_signature(value):
    signature = {}
    next_index = 1
    for explicit_index, value_type in FORMAT_SPECIFIER.findall(value):
        index = int(explicit_index) if explicit_index else next_index
        if not explicit_index:
            next_index += 1
        signature[index] = value_type
    return signature


def validate(catalog):
    errors = []
    for key, entry in catalog["strings"].items():
        localizations = entry.get("localizations", {})
        if set(localizations) != set(LANGS):
            errors.append(f"{key}: expected locales {LANGS}, got {sorted(localizations)}")

        expected_signature = placeholder_signature(key)
        for language, localization in localizations.items():
            if "stringUnit" in localization:
                values = [localization["stringUnit"]["value"]]
            else:
                plural = localization.get("variations", {}).get("plural", {})
                if "other" not in plural:
                    errors.append(f"{key}/{language}: plural is missing 'other'")
                values = [variation["stringUnit"]["value"] for variation in plural.values()]

            for value in values:
                actual_signature = placeholder_signature(value)
                if actual_signature != expected_signature:
                    errors.append(
                        f"{key}/{language}: placeholder signature "
                        f"{actual_signature} != {expected_signature} in {value!r}"
                    )

    if errors:
        raise ValueError("Invalid localization table:\n" + "\n".join(errors))


def encoded(catalog):
    return json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n"


# Xcode가 빌드 중 카탈로그를 다시 저장하며 붙이는 편집기 메타데이터. 번역 내용이 아니다.
XCODE_EDITOR_KEYS = {"extractionState"}


def comparable(catalog):
    """Drop Xcode editor metadata so --check compares only localized content, not formatting."""
    return {
        **catalog,
        "strings": {
            key: {k: v for k, v in entry.items() if k not in XCODE_EDITOR_KEYS}
            for key, entry in catalog.get("strings", {}).items()
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check",
        action="store_true",
        help="fail when the checked-in catalog differs from the generated catalog",
    )
    args = parser.parse_args()

    catalog = build()
    validate(catalog)
    contents = encoded(catalog)

    if args.check:
        try:
            with open(OUT, encoding="utf-8") as f:
                checked_in = json.load(f)
        except FileNotFoundError:
            print(f"Missing generated catalog: {os.path.normpath(OUT)}", file=sys.stderr)
            return 1
        except json.JSONDecodeError:
            checked_in = None
        # Xcode가 다시 저장하면 공백 형식과 extractionState만 바뀐다. 내용이 같으면 통과시킨다.
        if checked_in is None or comparable(checked_in) != comparable(catalog):
            print(
                "Localizable.xcstrings is out of date. "
                "Run: python3 scripts/gen_localizable.py",
                file=sys.stderr,
            )
            return 1
        print(f"Verified {len(catalog['strings'])} localization keys")
        return 0

    with open(OUT, "w", encoding="utf-8") as f:
        f.write(contents)
    print(f"Wrote {len(catalog['strings'])} keys to {os.path.normpath(OUT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

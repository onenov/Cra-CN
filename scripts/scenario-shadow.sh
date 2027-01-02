# The macOS whose window shadow a scenario's copy follows. `shadow_macos "<this Mac's version>"` prints what to set
# CRA_TEST_SHADOW_MACOS to, or nothing where the Mac's own version will do. On macOS 27.0 to 27.2 Cra keeps the system's
# shadow (WindowShadow.drawsShadow, #1672), and GitHub's Macs are on 27.0.1: every scenario that reads the drawn shadow
# failed there each night. They follow macOS 26 there; a scenario about another one sets it itself (shadowMacOS=).
shadow_macos() {
  case "$1" in 27|27.[012]|27.[012].*) echo 26 ;; esac
}

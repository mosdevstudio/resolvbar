cask "resolvbar" do
  version :latest
  sha256 :no_check

  url "https://github.com/mosdevstudio/resolvbar/releases/latest/download/ResolvBar.dmg"
  name "ResolvBar"
  desc "Fast, lightweight macOS menu bar DNS switcher"
  homepage "https://github.com/mosdevstudio/resolvbar"

  depends_on macos: ">= :sonoma"

  app "ResolvBar.app"

  zap trash: [
    "~/Library/Application Support/ResolvBar",
    "~/Library/Preferences/com.resolvbar.app.plist",
  ]
end

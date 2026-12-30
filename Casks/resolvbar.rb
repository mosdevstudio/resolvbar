cask "resolvbar" do
  version :latest
  sha256 :no_check

  url "https://github.com/mosdevstudio/resolvbar/releases/latest/download/Resolvbar.dmg"
  name "Resolvbar"
  desc "Fast, lightweight macOS menu bar DNS switcher"
  homepage "https://github.com/mosdevstudio/resolvbar"

  depends_on macos: ">= :sonoma"

  app "Resolvbar.app"

  zap trash: [
    "~/Library/Application Support/Resolvbar",
    "~/Library/Preferences/com.resolvbar.app.plist",
  ]
end

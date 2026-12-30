#!/bin/bash
# Prints the Homebrew cask for the zip that `./build.sh release` made.
#   ./cask.sh > ../homebrew-tap/Casks/snip.rb
set -euo pipefail
cd "$(dirname "$0")"
version=$(sed -n 's/^version=//p' build.sh)
sum=$(shasum -a 256 "build/Snip-$version.zip" | cut -d' ' -f1)
cat <<CASK
cask "snip" do
  version "$version"
  sha256 "$sum"

  url "https://github.com/Shrishesha4/snip/releases/download/v#{version}/Snip-#{version}.zip"
  name "Snip"
  desc "Screenshots and screen recordings from the menu bar"
  homepage "https://github.com/Shrishesha4/snip"

  livecheck do
    url :url
    regex(/^v?(\d+(?:\.\d+)+(?:-[a-z]+\.\d+)?)\$/i)
    strategy :github_releases do |json, regex|
      json.filter_map { |release| release["tag_name"]&.[](regex, 1) unless release["draft"] }
    end
  end

  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "Snip.app"
  binary "#{appdir}/Snip.app/Contents/MacOS/Snip", target: "snip"

  uninstall quit: "fyi.shesha.snip"

  zap trash: "~/Library/Preferences/fyi.shesha.snip.plist"

  caveats <<~EOS
    Snip needs macOS 15.2 or newer. It isn't notarized by Apple, so macOS stops it the first time you open it.
    To allow it: System Settings > Privacy & Security > Open Anyway.
  EOS
end
CASK

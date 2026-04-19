# Place this file in a separate tap repo: homebrew-waketime/Formula/waketime.rb
# Usage:
#   brew tap imneway/waketime
#   brew install waketime
#   bash "$(brew --prefix waketime)/finish-install.sh"   # one-time root setup
#   sudo brew services start waketime

class Waketime < Formula
  desc "macOS sleep controller with SwiftBar menu and scheduled auto-sleep"
  homepage "https://github.com/imneway/waketime"
  url "https://github.com/imneway/waketime/archive/refs/tags/v2.5.tar.gz"
  sha256 "REPLACE_WITH_SHA256_AFTER_RELEASE"
  license "MIT"

  depends_on :macos
  depends_on cask: "swiftbar"

  def install
    libexec.install "waketime-daemon.sh"
    libexec.install "waketime-timepicker.js"
    pkgshare.install "waketime.5s.sh"
    pkgshare.install "install.sh"
    pkgshare.install "README.md"
  end

  def post_install
    # Copy the SwiftBar plugin into the user's Plugins dir (user-writable, no sudo).
    plugin_dir = Pathname.new("#{ENV["HOME"]}/Library/Application Support/SwiftBar/Plugins")
    plugin_dir.mkpath
    plugin = plugin_dir/"waketime.5s.sh"
    plugin.write((pkgshare/"waketime.5s.sh").read)
    plugin.chmod(0755)
  end

  def caveats
    <<~EOS
      Two one-time setup steps remain (both require sudo):

      1. Place the time-picker helper and set up the config dir:
           sudo mkdir -p /usr/local/etc/waketime
           sudo cp #{opt_libexec}/waketime-timepicker.js /usr/local/etc/waketime/timepicker.js
           sudo chown -R "$USER":admin /usr/local/etc/waketime

      2. Start the daemon (keeps sleep behavior in sync):
           sudo brew services start waketime

      Open SwiftBar if it isn't running; the sun icon appears within ~5 s.
    EOS
  end

  service do
    run [opt_libexec/"waketime-daemon.sh"]
    require_root true
    keep_alive true
    log_path "/usr/local/etc/waketime/daemon-stdout.log"
    error_log_path "/usr/local/etc/waketime/daemon-stderr.log"
  end

  test do
    assert_predicate libexec/"waketime-daemon.sh", :exist?
    assert_predicate libexec/"waketime-timepicker.js", :exist?
  end
end

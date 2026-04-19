# Place this file in a separate tap repo: homebrew-nosleep/Formula/nosleep.rb
# Usage:
#   brew tap IMNEWAY/nosleep
#   brew install nosleep
#   bash "$(brew --prefix nosleep)/finish-install.sh"   # one-time root setup
#   sudo brew services start nosleep

class Nosleep < Formula
  desc "macOS sleep controller with SwiftBar menu and scheduled auto-sleep"
  homepage "https://github.com/IMNEWAY/NoSleep"
  url "https://github.com/IMNEWAY/NoSleep/archive/refs/tags/v2.5.tar.gz"
  sha256 "REPLACE_WITH_SHA256_AFTER_RELEASE"
  license "MIT"

  depends_on :macos
  depends_on cask: "swiftbar"

  def install
    libexec.install "nosleep-daemon.sh"
    libexec.install "nosleep-timepicker.js"
    pkgshare.install "nosleep.5s.sh"
    pkgshare.install "install.sh"
    pkgshare.install "README.md"
  end

  def post_install
    # Copy the SwiftBar plugin into the user's Plugins dir (user-writable, no sudo).
    plugin_dir = Pathname.new("#{ENV["HOME"]}/Library/Application Support/SwiftBar/Plugins")
    plugin_dir.mkpath
    plugin = plugin_dir/"nosleep.5s.sh"
    plugin.write((pkgshare/"nosleep.5s.sh").read)
    plugin.chmod(0755)
  end

  def caveats
    <<~EOS
      Two one-time setup steps remain (both require sudo):

      1. Place the time-picker helper and set up the config dir:
           sudo mkdir -p /usr/local/etc/nosleep
           sudo cp #{opt_libexec}/nosleep-timepicker.js /usr/local/etc/nosleep/timepicker.js
           sudo chown -R "$USER":admin /usr/local/etc/nosleep

      2. Start the daemon (keeps sleep behavior in sync):
           sudo brew services start nosleep

      Open SwiftBar if it isn't running; the sun icon appears within ~5 s.
    EOS
  end

  service do
    run [opt_libexec/"nosleep-daemon.sh"]
    require_root true
    keep_alive true
    log_path "/usr/local/etc/nosleep/daemon-stdout.log"
    error_log_path "/usr/local/etc/nosleep/daemon-stderr.log"
  end

  test do
    assert_predicate libexec/"nosleep-daemon.sh", :exist?
    assert_predicate libexec/"nosleep-timepicker.js", :exist?
  end
end

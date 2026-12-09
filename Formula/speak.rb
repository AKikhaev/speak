class Speak < Formula
  desc "Agent-ready text-to-speech command-line tool for macOS with a voice picker"
  homepage "https://github.com/AKikhaev/speak"
  license "MIT"
  head "https://github.com/AKikhaev/speak.git", branch: "main"

  depends_on :macos

  def install
    content = (buildpath/"speak.swift").read
    content = "#!/usr/bin/swift\n#{content}" unless content.start_with?("#!")
    (bin/"speak").write content
    (bin/"speak").chmod 0755
  end

  def caveats
    <<~EOS
      speak runs through the Apple-signed swift interpreter, so the swift command must be available.
      If it is missing, install the Command Line Tools:
        xcode-select --install
    EOS
  end

  test do
    assert_match "speak", shell_output("#{bin}/speak version")
  end
end

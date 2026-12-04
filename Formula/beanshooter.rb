class Beanshooter < Formula
  desc "JMX enumeration and attacking tool"
  homepage "https://github.com/tkla1/beanshooter"
  url "https://github.com/tkla1/beanshooter/releases/download/v5.0.0-tk.1/beanshooter-5.0.0-jar-with-dependencies.jar"
  sha256 "416edebcec9bb86a059319a03a9d20b916e813b4ba2985a12a6c773dca7f07f6"
  license "GPL-3.0-only"
  version "5.0.0"

  depends_on "openjdk@21"
  depends_on "tkla1/beanshooter/ysoserial"

  def install
    libexec.install "beanshooter-#{version}-jar-with-dependencies.jar" => "beanshooter.jar"
    yso = Formula["tkla1/beanshooter/ysoserial"]
    # beanshooter builds ysoserial payloads inside its own JVM, so it needs the
    # same module flags. For "serial", --yso defaults to the brew ysoserial jar.
    (bin/"beanshooter").write <<~SH
      #!/bin/bash
      args=("$@")
      if [ "$1" = "serial" ]; then
        has_yso=0
        for a in "$@"; do [ "$a" = "--yso" ] && has_yso=1; done
        [ $has_yso -eq 0 ] && args+=(--yso "#{yso.opt_libexec}/ysoserial.jar")
      fi
      java="${BEANSHOOTER_JAVA:-#{Formula["openjdk@21"].opt_bin}/java}"
      flags=(#{yso.class.jvm_flags.join(" ")})
      # Java 8 and older have no module system and reject these flags.
      "$java" -version 2>&1 | grep -q 'version "1\\.' && flags=()
      exec "$java" "${flags[@]}" -jar "#{libexec}/beanshooter.jar" "${args[@]}"
    SH
  end

  def caveats
    <<~EOS
      `beanshooter serial` uses the ysoserial jar from the ysoserial formula
      unless you pass --yso yourself. ysoserial is also on your PATH.
    EOS
  end

  test do
    assert_match "beanshooter v#{version}", shell_output("#{bin}/beanshooter --help", 1)
  end
end

class Ysoserial < Formula
  desc "Generate payloads that exploit unsafe Java object deserialization"
  homepage "https://github.com/Y4er/ysoserial"
  url "https://github.com/Y4er/ysoserial/releases/download/latest/ysoserial-0.0.6-SNAPSHOT-all.jar"
  sha256 "da275420fa996bd18c4f0f7657b611f8e88234c97bd0efb4f46534d0143a545e"
  license "MIT"
  version "0.0.6-y4er.1"

  depends_on "openjdk@21"

  # Modern JDKs block the reflection ysoserial needs. These flags open the
  # internal packages its gadgets touch. Shared with the beanshooter formula.
  def self.jvm_flags
    %w[
      --add-opens=java.base/java.lang=ALL-UNNAMED
      --add-opens=java.base/java.lang.reflect=ALL-UNNAMED
      --add-opens=java.base/java.util=ALL-UNNAMED
      --add-opens=java.base/java.util.concurrent=ALL-UNNAMED
      --add-opens=java.base/java.net=ALL-UNNAMED
      --add-opens=java.base/java.io=ALL-UNNAMED
      --add-opens=java.base/sun.reflect.annotation=ALL-UNNAMED
      --add-opens=java.base/jdk.internal.reflect=ALL-UNNAMED
      --add-opens=java.base/java.text=ALL-UNNAMED
      --add-opens=java.base/java.math=ALL-UNNAMED
      --add-opens=java.base/java.security=ALL-UNNAMED
      --add-opens=java.rmi/sun.rmi.server=ALL-UNNAMED
      --add-opens=java.rmi/sun.rmi.transport=ALL-UNNAMED
      --add-opens=java.rmi/java.rmi.server=ALL-UNNAMED
      --add-opens=java.management/javax.management=ALL-UNNAMED
      --add-opens=java.management/javax.management.openmbean=ALL-UNNAMED
      --add-opens=java.xml/com.sun.org.apache.xalan.internal.xsltc.trax=ALL-UNNAMED
      --add-opens=java.xml/com.sun.org.apache.xalan.internal.xsltc.runtime=ALL-UNNAMED
      --add-opens=java.desktop/java.beans=ALL-UNNAMED
      --add-opens=java.desktop/javax.swing=ALL-UNNAMED
      --add-opens=java.desktop/javax.swing.event=ALL-UNNAMED
      --add-opens=java.naming/javax.naming=ALL-UNNAMED
      --add-opens=java.naming/com.sun.jndi.ldap=ALL-UNNAMED
      --add-opens=java.sql/java.sql=ALL-UNNAMED
      --add-exports=java.xml/com.sun.org.apache.xalan.internal.xsltc.trax=ALL-UNNAMED
      --add-exports=java.xml/com.sun.org.apache.xalan.internal.xsltc.runtime=ALL-UNNAMED
      --add-exports=java.xml/com.sun.org.apache.xalan.internal.xsltc=ALL-UNNAMED
      --add-exports=java.base/sun.reflect.annotation=ALL-UNNAMED
      --add-exports=java.rmi/sun.rmi.server=ALL-UNNAMED
      --add-exports=java.base/jdk.internal.reflect=ALL-UNNAMED
      --add-exports=java.rmi/sun.rmi.transport.tcp=ALL-UNNAMED
      --add-exports=java.rmi/sun.rmi.transport=ALL-UNNAMED
      --add-opens=java.rmi/sun.rmi.transport.tcp=ALL-UNNAMED
    ]
  end

  def install
    libexec.install "ysoserial-0.0.6-SNAPSHOT-all.jar" => "ysoserial.jar"
    (bin/"ysoserial").write <<~SH
      #!/bin/bash
      # YSOSERIAL_JAVA=/path/to/jdk8/bin/java runs the Java-8-only gadgets.
      java="${YSOSERIAL_JAVA:-#{Formula["openjdk@21"].opt_bin}/java}"
      flags=(#{self.class.jvm_flags.join(" ")})
      # Java 8 and older have no module system and reject these flags.
      "$java" -version 2>&1 | grep -q 'version "1\\.' && flags=()
      exec "$java" "${flags[@]}" -jar "#{libexec}/ysoserial.jar" "$@"
    SH
  end

  def caveats
    <<~EOS
      ysoserial.jar is at:
        #{opt_libexec}/ysoserial.jar

      This is the Y4er fork, which is API compatible with the frohoff jar and
      adds payloads such as CommonsCollections8/12, Jython2 and several
      CommonsBeanutils variants. Gadgets whose command starts with CLASS: or
      FILE: resolve helper classes through the context class loader; beanshooter
      sets it for you. Note that this fork cannot generate Spring1/Spring2, and
      Jackson1/2 and Fastjson1/2 fail on Java 15+.

      CommonsCollections5, Groovy1, MozillaRhino1, Vaadin1, JRMPListener,
      JSON1 and Hibernate2 do not work on Java 17+. For those, run with a
      Java 8 runtime:
        YSOSERIAL_JAVA=/path/to/jdk8/bin/java ysoserial CommonsCollections5 id
    EOS
  end

  test do
    assert_operator shell_output("#{bin}/ysoserial URLDNS http://127.0.0.1/").bytesize, :>, 100
    assert_operator shell_output("#{bin}/ysoserial CommonsCollections1 id").bytesize, :>, 1000
    # Payload that only exists in the Y4er fork.
    assert_operator shell_output("#{bin}/ysoserial CommonsCollections12 id").bytesize, :>, 1000
  end
end

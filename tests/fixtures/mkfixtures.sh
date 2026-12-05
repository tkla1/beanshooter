#!/usr/bin/env bash
# Builds the two fixture jars used by the generate-boundary test.
set -euo pipefail
JAVAC="${JAVA_HOME:?}/bin/javac"
JAR="${JAVA_HOME:?}/bin/jar"

# --release exists only on JDK 9+. JDK 8 needs the older -source/-target pair.
if "$JAVAC" --release 8 -version >/dev/null 2>&1; then
    RELEASE=(--release 8)
else
    RELEASE=(-source 8 -target 8)
fi
cd "$(dirname "$0")"

rm -rf classes-static classes-invoke out
mkdir -p classes-static/ysoserial/payloads classes-invoke/ysoserial/payloads out

cat > classes-static/ysoserial/payloads/ObjectPayload.java <<'SRC'
package ysoserial.payloads;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Utils
    {
        static
        {
            if (true)
                throw new AssertionError("static initialisation failure");
        }

        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            return null;
        }
    }
}
SRC

cat > classes-invoke/ysoserial/payloads/ObjectPayload.java <<'SRC'
package ysoserial.payloads;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Utils
    {
        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            throw new StackOverflowError("reflective invocation failure");
        }
    }
}
SRC

"$JAVAC" "${RELEASE[@]}" -nowarn -d classes-static classes-static/ysoserial/payloads/ObjectPayload.java
"$JAVAC" "${RELEASE[@]}" -nowarn -d classes-invoke classes-invoke/ysoserial/payloads/ObjectPayload.java

"$JAR" cf out/error-on-init.jar -C classes-static ysoserial
"$JAR" cf out/error-on-invoke.jar -C classes-invoke ysoserial

echo "built: $(pwd)/out"

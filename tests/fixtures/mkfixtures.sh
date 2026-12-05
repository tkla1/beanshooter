#!/usr/bin/env bash
# Builds the two fixture jars used by the generate-boundary test.
set -euo pipefail
JAVAC="${JAVA_HOME:?}/bin/javac"
JAR="${JAVA_HOME:?}/bin/jar"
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

"$JAVAC" --release 8 -d classes-static classes-static/ysoserial/payloads/ObjectPayload.java
"$JAVAC" --release 8 -d classes-invoke classes-invoke/ysoserial/payloads/ObjectPayload.java

"$JAR" cf out/error-on-init.jar -C classes-static ysoserial
"$JAR" cf out/error-on-invoke.jar -C classes-invoke ysoserial

echo "built: $(pwd)/out"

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

rm -rf classes-static classes-invoke classes-hostile classes-diagnostic classes-plain classes-sparse classes-lazy out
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

# A jar whose entry point throws an exception that cannot even be described: getMessage()
# itself throws. Reporting the failure must not become a second failure.
mkdir -p classes-hostile/ysoserial/payloads out
cat > classes-hostile/ysoserial/payloads/ObjectPayload.java <<'SRC'
package ysoserial.payloads;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Hostile extends RuntimeException
    {
        private static final long serialVersionUID = 1L;

        @Override
        public String getMessage()
        {
            throw new IllegalStateException("getMessage is hostile");
        }
    }

    class Utils
    {
        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            throw new Hostile();
        }
    }
}
SRC

"$JAVAC" "${RELEASE[@]}" -nowarn -d classes-hostile classes-hostile/ysoserial/payloads/ObjectPayload.java
"$JAR" cf out/hostile-message.jar -C classes-hostile ysoserial

# A jar whose failure cannot even be classified safely. getCause() and close() are both
# foreign code: an exception class that throws from getCause() and a loader that refuses to
# close must not turn a caught failure into an escaping one.
mkdir -p classes-diagnostic/ysoserial/payloads out
cat > classes-diagnostic/ysoserial/payloads/ObjectPayload.java <<'SRC'
package ysoserial.payloads;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Diagnostic extends IllegalArgumentException
    {
        private static final long serialVersionUID = 1L;

        @Override
        public Throwable getCause()
        {
            throw new AssertionError("inert diagnostic accessor failed");
        }
    }

    class Utils
    {
        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            throw new Diagnostic();
        }
    }
}
SRC

"$JAVAC" "${RELEASE[@]}" -nowarn -d classes-diagnostic classes-diagnostic/ysoserial/payloads/ObjectPayload.java
"$JAR" cf out/diagnostic-cause.jar -C classes-diagnostic ysoserial

# A jar whose entry point throws a plain failure, used to prove that inspection itself
# survives a loader that refuses to close.
mkdir -p classes-plain/ysoserial/payloads out
cat > classes-plain/ysoserial/payloads/ObjectPayload.java <<'SRC'
package ysoserial.payloads;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Utils
    {
        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            throw new IllegalStateException("plain failure");
        }
    }
}
SRC

"$JAVAC" "${RELEASE[@]}" -nowarn -d classes-plain classes-plain/ysoserial/payloads/ObjectPayload.java
"$JAR" cf out/failing.jar -C classes-plain ysoserial

# A jar whose payload index is incomplete: getPayloadClasses() reports only one class,
# although another payload class is physically present in the jar. The inventory must
# attribute that class to the library anyway, because the resolver does.
mkdir -p classes-sparse/ysoserial/payloads out
cat > classes-sparse/ysoserial/payloads/ObjectPayload.java <<'SRC'
package ysoserial.payloads;

import java.util.Collections;
import java.util.Set;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Utils
    {
        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            return new StringBuilder(payloadArg);
        }

        public static Set<Class<?>> getPayloadClasses()
        {
            return Collections.<Class<?>>singleton(Listed.class);
        }
    }
}

class Listed {}

class CommonsCollections6 {}
SRC

"$JAVAC" "${RELEASE[@]}" -nowarn -d classes-sparse classes-sparse/ysoserial/payloads/ObjectPayload.java
"$JAR" cf out/sparse.jar -C classes-sparse ysoserial

# A jar whose payload index cannot be built at all. The library stays usable, so the
# inventory must show "?" rather than claiming the payloads are absent.
mkdir -p classes-lazy/ysoserial/payloads out
cat > classes-lazy/ysoserial/payloads/ObjectPayload.java <<'SRC'
package ysoserial.payloads;

import java.util.Set;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Utils
    {
        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            return new StringBuilder(payloadArg);
        }

        public static Set<Class<?>> getPayloadClasses()
        {
            throw new AssertionError("index unavailable");
        }
    }
}
SRC

"$JAVAC" "${RELEASE[@]}" -nowarn -d classes-lazy classes-lazy/ysoserial/payloads/ObjectPayload.java
"$JAR" cf out/lazy.jar -C classes-lazy ysoserial

echo "built: $(pwd)/out"

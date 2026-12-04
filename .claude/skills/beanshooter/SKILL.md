---
name: beanshooter
description: Build and drive beanshooter, the JMX enumeration and attacking tool in this repo, against authorized JMX endpoints (RMI, JMXMP, Jolokia). Use when asked to enumerate a JMX service, check for unauthenticated access or deserialization exposure, brute-force JMX credentials, list or interact with MBeans, or run beanshooter actions (enum, brute, serial, deploy, tonka, tomcat, diagnostic, hotspot, recorder, mlet, standard, model, jolokia). Also use when building the project jar or spinning up the example servers for testing.
---

# beanshooter

beanshooter is a JMX enumeration and attacking tool for authorized security testing of JMX endpoints. This skill covers building it, running its actions, and using the bundled example servers.

## Authorized use only

beanshooter is an offensive security tool. Only run it against endpoints the operator owns or has written permission to test (for example, their own lab, the bundled example servers, or an engagement with a signed scope). Do not scan or attack arbitrary hosts. If a target's authorization is unclear, ask before running anything that touches a remote host. The example servers under `docker/` are safe local practice targets.

## Build

beanshooter is a Maven project targeting Java 8+. From the repo root:

```
mvn package
```

This produces `target/beanshooter-<version>-jar-with-dependencies.jar` (the fat jar you run). Invoke it with:

```
java -jar target/beanshooter-<version>-jar-with-dependencies.jar <action> ...
```

In this repo the version is in `pom.xml` (`<version>`). The README examples use a `beanshooter` command alias standing in for `java -jar <the-fat-jar>`; substitute the real jar path.

## Command shape

Most actions follow:

```
beanshooter <action> <host> <port> [action args] [options]
```

`host` and `port` are the JMX endpoint. For RMI the port is the registry port (commonly 1090, 9010, etc.). Run any action with `-h` to see its exact positional args and options, for example `java -jar <jar> enum -h`.

## Connection options (available on most actions)

- `--ssl` use TLS for the connection. Retry with and without it when a connection fails.
- `--jmxmp` use the JMXMP transport instead of RMI.
- `--jolokia` connect over the Jolokia HTTP protocol; `--jolokia-endpoint <path>` sets the endpoint (default `/jolokia/`); `--jolokia-proxy`, `--jolokia-proxy-user`, `--jolokia-proxy-pass` target a backend when Jolokia runs in proxy mode.
- `--username <user>` / `--password <pass>` JMX credentials.
- `--sasl <mechanism>` SASL mechanism for JMXMP endpoints.
- `--jndi <string>` explicit JNDI connection string.
- `--bound-name`, `--overwrite-host`, `--overwrite-port`, `--objid-server`, `--objid-connection` target specific RMI registry bindings or ObjIDs.
- `--follow` follow redirects to a different server.

Global: `--verbose`, `--stack-trace`, `--no-color`, `--config <file>`, `--plugin <file>`.

## Core actions

Start with `enum`, then narrow down.

- **enum** `<host> <port>` - first thing to run. Checks whether auth is required and whether the endpoint allows pre-auth deserialization, and (with access) lists non-default MBeans and tomcat users. Works over RMI, JMXMP (`--jmxmp`), and Jolokia (`--jolokia`).
- **list** `<host> <port>` - list registered MBeans. Narrow with `--class-filter <f>` / `--obj-filter <f>`.
- **info** `<host> <port> [objname]` - show attribute and method info for an MBean.
- **attr** `<host> <port> <objname> <attribute> [value]` - get or set an MBean attribute. Use `--type <type>` to coerce the value (e.g. `boolean`).
- **invoke** `<host> <port> <objname>` `--signature '<method(sig)>' [args...]` - call a method on an MBean.
- **brute** `<host> <port>` - brute-force JMX credentials. `--username`/`--password`, `--username-file`/`--password-file`, `--threads <n>`, `--first` (stop on first hit). Wordlist defaults come from `beanshooter/config.properties` and `beanshooter/default-credentials.txt`.
- **serial** `<host> <port> <gadget> <cmd>` - deserialization attack. Needs ysoserial: pass `--yso <path>` or set the default in `beanshooter/config.properties` (`yso=`). `--preauth` for pre-auth deserialization, `--no-canary` to skip the canary check.
- **deploy** / **undeploy** `<host> <port> <class> <objname>` - deploy or remove an MBean. Deploy supports `--jar-file`, `--stager-url`, `--stager-host`, `--stager-port`, `--no-stager`.
- **stager** `<host> <port> <bean>` - start a stager server that delivers MBean jars to the target.
- **model** / **standard** - create a RequiredModelMBean / StandardMBean on the server (post-exploitation primitives). `standard <host> <port> {exec,upload,tonka} [args]`.
- **jolokia** `<host> <port> <proxy-host> <proxy-port>` - trigger an outbound RMI/LDAP connection via Jolokia; `--ldap`, `--lookup <name>`.

## MBean-specific action groups

Each has sub-actions; run `java -jar <jar> <group> -h` for the list.

- **tonka** - general-purpose implant bean. Sub-actions: `exec`, `execarray`, `shell` (semi-interactive), `upload`, `download`, `deploy`, `undeploy`, `export`, `status`, `stats`, `info`, `invoke`, `attr`, `version`. Example: `tonka exec <host> <port> id`. `tonka deploy` and `tonka export` build/stage the bean (`--stager-url`, `--export-dir`).
- **tomcat** - `MemoryUserDatabaseMBean` user management: `dump` (extract credentials), `list`, `write` (deploy a file, e.g. a JSP), plus generic `attr`/`info`/`invoke`.
- **diagnostic** - Diagnostic Command MBean: `read`, `load`, `logfile`, `nolog`, `cmdline`, `props`.
- **hotspot** - HotSpot Diagnostic MBean: `dump` (heap dump), `list`, `get`, `set`.
- **recorder** - JFR Flight Recorder: `new`, `start`, `stop`, `dump`, `read`, `save`.
- **mlet** - `load` additional beans dynamically from a stager URL (`--class-name`, `--object-name`, `--jar-file`).

## Example servers for practice

The `docker/` folder holds practice targets you can build and attack locally: `jmx-example-server`, `tomcat`, `jolokia`, `wildfly`. Build and run one, then point beanshooter at it. Prebuilt images are also on the GitHub Container Registry (see README "Example Server"). Use these, not third-party hosts, when demonstrating or testing beanshooter behavior.

## Tips

- Always `enum` first to learn auth and deserialization posture before choosing an attack action.
- When a connection fails, retry toggling `--ssl`, and for non-RMI endpoints try `--jmxmp` or `--jolokia`.
- ysoserial is not bundled: `serial` and some gadget-based paths need `--yso <ysoserial.jar>` or the `yso=` config entry.
- The README in this repo has worked, annotated transcripts for every action; consult it for expected output and edge cases (JMXMP/SASL, Jolokia, JBoss remoting in `docs/`).

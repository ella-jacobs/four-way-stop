# Makefile -- entry points for model-checking the four-way stop specs.
#
#   make fetch     download the pinned TLA+ tools jar into tools/ (not committed)
#   make check     run every model in TLC and assert the expected verdicts
#   make selftest  test check.sh's own error handling (no Java or jar needed)
#   make test      selftest, then check
#   make trace     regenerate docs/naive-deadlock-trace.txt from a fresh TLC run
#   make naive     show TLC's raw output for the naive (deadlocking) spec
#   make fixed     show TLC's raw output for the fixed spec
#   make clean     remove TLC scratch output
#
# Override JAVA or TLA2TOOLS on the command line if needed, e.g.
#   make check TLA2TOOLS=$HOME/Downloads/tla2tools.jar

# Pinned release of the official TLA+ tools (TLC 2.19). The checksum makes
# `make fetch` refuse a jar that is not byte-for-byte the release asset.
TLA_VERSION := v1.7.4
TLA_URL     := https://github.com/tlaplus/tlaplus/releases/download/$(TLA_VERSION)/tla2tools.jar
TLA_SHA256  := 936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88

JAVA      ?= java
TLA2TOOLS ?= tools/tla2tools.jar
export JAVA TLA2TOOLS

# naive and fixed run TLC from inside specs/, so they need an absolute jar
# path. It is built by hand because $(abspath) splits paths at spaces.
JAR := $(if $(filter /%,$(TLA2TOOLS)),$(TLA2TOOLS),$(CURDIR)/$(TLA2TOOLS))

# TLC's exit code when it finds a deadlock (the naive spec's expected result).
TLC_EXIT_DEADLOCK := 11

# Same JVM and TLC flags as scripts/check.sh, so `make naive` prints the
# exact counterexample saved in docs/. ParallelGC is the collector TLC asks
# for (it warns without it); java.io.tmpdir keeps the modules TLC unpacks
# under build/. Paths are quoted so a checkout path with spaces works.
TLC := "$(JAVA)" -XX:+UseParallelGC -Djava.io.tmpdir="$(CURDIR)/build/tmp" \
       -cp "$(JAR)" tlc2.TLC -workers 1 -fp 0 -cleanup

.PHONY: check selftest test trace naive fixed require-jar fetch clean

check:
	@scripts/check.sh

selftest:
	@scripts/selftest.sh

# The usual "run the tests" command: the self-test first (fast, no Java),
# then every model.
test: selftest check

trace:
	@scripts/check.sh --write-trace

# The naive spec deadlocks by design, so TLC's deadlock exit code counts as
# success here. Any other failure (a parse error, Java not starting) still
# fails the target.
naive: require-jar
	@mkdir -p build/tmp
	cd specs && $(TLC) -metadir ../build/naive \
	  -config FourWayStop_Naive.cfg FourWayStop_Naive.tla \
	  || [ $$? -eq $(TLC_EXIT_DEADLOCK) ]

fixed: require-jar
	@mkdir -p build/tmp
	cd specs && $(TLC) -metadir ../build/fixed \
	  -config FourWayStop.cfg FourWayStop.tla

# Same message as check.sh when the jar is missing, instead of a Java
# ClassNotFoundException.
require-jar:
	@test -f "$(JAR)" || { echo "$(JAR) not found (run 'make fetch' or set TLA2TOOLS)" >&2; exit 2; }

fetch: tools/tla2tools.jar

# sha256sum is the usual tool on Linux and shasum on macOS; either will do.
tools/tla2tools.jar:
	mkdir -p tools
	curl -fsSL -o $@.part $(TLA_URL)
	echo "$(TLA_SHA256)  $@.part" | \
	  if command -v sha256sum >/dev/null 2>&1; then sha256sum -c -; \
	  else shasum -a 256 -c -; fi
	mv $@.part $@

# Newer TLC releases also write *_TTrace_* files next to the specs.
clean:
	rm -rf build specs/states tests/states specs/*_TTrace_* tests/*_TTrace_*

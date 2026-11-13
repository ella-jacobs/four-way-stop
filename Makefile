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

# Same JVM and TLC flags as scripts/check.sh, so `make naive` prints the
# exact counterexample saved in docs/. ParallelGC is the collector TLC asks
# for (it warns without it).
TLC := $(JAVA) -XX:+UseParallelGC -cp $(abspath $(TLA2TOOLS)) tlc2.TLC \
       -workers 1 -fp 0 -cleanup

.PHONY: check selftest test trace naive fixed fetch clean

check:
	@scripts/check.sh

selftest:
	@scripts/selftest.sh

# The usual "run the tests" command: the self-test first (fast, no Java),
# then every model.
test: selftest check

trace:
	@scripts/check.sh --write-trace

# TLC exits non-zero here because the naive spec deadlocks by design; `|| true`
# keeps make from reporting that expected result as a build failure.
naive:
	cd specs && $(TLC) -metadir ../build/naive \
	  -config FourWayStop_Naive.cfg FourWayStop_Naive.tla || true

fixed:
	cd specs && $(TLC) -metadir ../build/fixed \
	  -config FourWayStop.cfg FourWayStop.tla

fetch: tools/tla2tools.jar

tools/tla2tools.jar:
	mkdir -p tools
	curl -fsSL -o $@.part $(TLA_URL)
	echo "$(TLA_SHA256)  $@.part" | shasum -a 256 -c -
	mv $@.part $@

clean:
	rm -rf build specs/states tests/states

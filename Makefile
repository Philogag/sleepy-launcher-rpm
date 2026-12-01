# Local convenience wrapper. COPR itself uses .copr/Makefile.
#
#   make srpm    # generate sleepy-launcher.src.rpm into ./tmp
#
SPEC := $(CURDIR)/sleepy-launcher.spec

.PHONY: srpm

srpm:
	./scripts/srpm-make.sh "$(SPEC)" "$(CURDIR)/tmp"

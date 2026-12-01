# Entry point for COPR's `make_srpm` SRPM build method.
#
# COPR clones the repository and invokes:
#
#   make -f <cloned_repo>/.copr/Makefile srpm outdir="<outdir>" spec="<spec>"
#
# with the working directory set to the configured Subdirectory. Every path is
# therefore resolved from this Makefile's own location, not from $(CURDIR).
#
# The target runs as root with network access inside a mock chroot: it may
# download the upstream tarball and install the tools it needs.

REPO_ROOT := $(abspath $(dir $(firstword $(MAKEFILE_LIST)))/..)

# Defaults only matter for local runs (`make -f .copr/Makefile srpm`); COPR
# always passes both variables explicitly.
spec   ?= $(REPO_ROOT)/sleepy-launcher.spec
outdir ?= $(CURDIR)/tmp

.PHONY: srpm

srpm:
	$(REPO_ROOT)/scripts/srpm-make.sh "$(spec)" "$(outdir)"

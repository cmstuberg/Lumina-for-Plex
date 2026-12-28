PRODUCT := tlscheck
SRCS    := tlscheck.c

all: $(B)/$(PRODUCT)

include ../../mk/ppc.mk
include ../../mk/tls.mk
CFLAGS += -I../support

# Runs the fat binary, then each slice on its own (the G5 can execute all three).
test: $(B)/$(PRODUCT)
	PPC_TLS_CAFILE=$(TLS_CACERT) $(B)/$(PRODUCT)
	for c in $(CPUS); do printf -- "--- %s slice: " $$c; PPC_TLS_CAFILE=$(TLS_CACERT) $(B)/$$c/$(PRODUCT) > $(B)/$$c.log 2>&1 || { echo; cat $(B)/$$c.log; exit 1; }; tail -1 $(B)/$$c.log; done

clean:
	rm -rf build build-leopard

.PHONY: all test clean

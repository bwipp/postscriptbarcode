NAME = postscriptbarcode

LUAJIT ?= luajit

PREFIX = /usr/local
LUADIR = $(PREFIX)/share/lua/5.1

# A library without the symbols that the binding requires
STUBDIR = test_stub_lib

.PHONY: all test clean install uninstall

all:

test:
	LD_LIBRARY_PATH=../../c:$(LD_LIBRARY_PATH) DYLD_LIBRARY_PATH=../../c:$(DYLD_LIBRARY_PATH) \
		$(LUAJIT) $(NAME)_test.lua
	mkdir -p $(STUBDIR)
	$(CC) -shared -o $(STUBDIR)/lib$(NAME).so.1 -x c /dev/null
	LD_LIBRARY_PATH=$(STUBDIR):$(LD_LIBRARY_PATH) DYLD_LIBRARY_PATH=$(STUBDIR):$(DYLD_LIBRARY_PATH) \
		$(LUAJIT) -e 'package.path = "./?.lua;" .. package.path local ok, err = pcall(require, "$(NAME)") assert(not ok and err:find("lacks bwipp_load: a newer", 1, true), err)'

install: $(NAME).lua
	install -d $(DESTDIR)$(LUADIR)
	install -m 0644 $(NAME).lua $(DESTDIR)$(LUADIR)

uninstall:
	$(RM) $(DESTDIR)$(LUADIR)/$(NAME).lua

clean:
	$(RM) test_barcode_lua.ps
	$(RM) -r $(STUBDIR)

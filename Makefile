# quirc -- QR-code recognition library
# Copyright (C) 2010-2012 Daniel Beer <dlbeer@gmail.com>
#
# Permission to use, copy, modify, and/or distribute this software for any
# purpose with or without fee is hereby granted, provided that the above
# copyright notice and this permission notice appear in all copies.
#
# THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
# WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
# MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
# ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
# WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
# ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
# OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

CC ?= gcc
AR ?= ar
PREFIX ?= /usr/local
INSTALL ?= install

# pkg-config output for the optional SDL/OpenCV dependencies. Errors are
# discarded so that a missing package leaves the flags empty (the
# affected targets then fail with a clear missing-header message) rather
# than injecting pkg-config's error text into every compiler command
# line.
SDL_CFLAGS := $(shell pkg-config --cflags sdl 2>/dev/null)
SDL_LIBS := $(shell pkg-config --libs sdl 2>/dev/null)
OPENCV_CFLAGS := $(shell pkg-config --cflags opencv4 2>/dev/null)
OPENCV_LIBS := $(shell pkg-config --libs opencv4 2>/dev/null)

LIB_VERSION = 1.2

ifeq ($(shell uname), Darwin)
    LIB_SUFFIX := dylib
    VERSIONED_LIB_SUFFIX := $(LIB_VERSION).$(LIB_SUFFIX)
else
    LIB_SUFFIX := so
    VERSIONED_LIB_SUFFIX := $(LIB_SUFFIX).$(LIB_VERSION)
endif

# NDEBUG: a library must not abort() its host process on malformed input,
# so internal QUIRC_ASSERT checks are compiled out of release builds.
CFLAGS ?= -O3 -Wall -fPIC -DNDEBUG
QUIRC_CFLAGS = -Ilib $(CFLAGS)

# Apple's compiler doesn't search the Homebrew prefix by default, so
# dependencies like libjpeg/libpng installed via brew wouldn't be found.
ifeq ($(shell uname), Darwin)
    BREW_PREFIX := $(shell brew --prefix 2>/dev/null)
    ifneq ($(BREW_PREFIX),)
        QUIRC_CFLAGS += -I$(BREW_PREFIX)/include
        LDFLAGS += -L$(BREW_PREFIX)/lib
    endif
endif
LIB_OBJ = \
    lib/decode.o \
    lib/identify.o \
    lib/quirc.o \
    lib/version_db.o
DEMO_OBJ = \
    demo/camera.o \
    demo/mjpeg.o \
    demo/convert.o
DEMO_UTIL_OBJ = \
    demo/dthash.o \
    demo/demoutil.o

QUIRC_CXXFLAGS = $(QUIRC_CFLAGS) $(OPENCV_CFLAGS) --std=c++17

.PHONY: all test corpus fuzz v4l sdl opencv install uninstall clean

all: libquirc.$(LIB_SUFFIX) qrtest

test: unit_tests
	./unit_tests

unit_tests: tests/unit/unit_tests.o libquirc.a
	$(CC) -o $@ tests/unit/unit_tests.o libquirc.a $(LDFLAGS) -lm

# Regression corpus: decode the committed images and check payloads.
# Needs libpng (via the shared dbgutil loader).
corpus: check_corpus
	./check_corpus tests/corpus/manifest.txt tests/corpus/images

check_corpus: tests/corpus/check_corpus.o tests/dbgutil.o libquirc.a
	$(CC) -o $@ tests/corpus/check_corpus.o tests/dbgutil.o libquirc.a \
		$(LDFLAGS) -lm -ljpeg -lpng

tests/corpus/check_corpus.o: tests/corpus/check_corpus.c
	$(CC) $(QUIRC_CFLAGS) -Itests -o $@ -c $<

# Fuzz harnesses. Require a clang with libFuzzer; build and run e.g.:
#   make fuzz CC=clang
# then ./fuzz_decode -runs=1000000 (Ctrl-C to stop).
# -fno-sanitize-recover=all makes UBSan abort (rather than print and
# continue) so libFuzzer treats undefined behavior as a crash.
FUZZ_FLAGS = -g -O1 -fsanitize=fuzzer,address,undefined \
	-fno-sanitize-recover=all -Ilib

fuzz: fuzz_decode fuzz_identify

fuzz_decode: tests/fuzz/fuzz_decode.c $(LIB_OBJ:.o=.c)
	$(CC) $(FUZZ_FLAGS) -o $@ tests/fuzz/fuzz_decode.c \
		lib/decode.c lib/identify.c lib/quirc.c lib/version_db.c -lm

fuzz_identify: tests/fuzz/fuzz_identify.c $(LIB_OBJ:.o=.c)
	$(CC) $(FUZZ_FLAGS) -o $@ tests/fuzz/fuzz_identify.c \
		lib/decode.c lib/identify.c lib/quirc.c lib/version_db.c -lm

v4l: quirc-scanner

sdl: inspect quirc-demo

opencv: inspect-opencv quirc-demo-opencv

qrtest: tests/dbgutil.o tests/qrtest.o libquirc.a
	$(CC) -o $@ tests/dbgutil.o tests/qrtest.o libquirc.a $(LDFLAGS) -lm -ljpeg -lpng

inspect: tests/dbgutil.o tests/inspect.o libquirc.a
	$(CC) -o $@ tests/dbgutil.o tests/inspect.o libquirc.a $(LDFLAGS) -lm -ljpeg -lpng $(SDL_LIBS) -lSDL_gfx

inspect-opencv: tests/dbgutil.o tests/inspect_opencv.o libquirc.a
	$(CXX) -o $@ tests/dbgutil.o tests/inspect_opencv.o libquirc.a $(LDFLAGS) -lm -ljpeg -lpng $(OPENCV_LIBS)

quirc-demo: $(DEMO_OBJ) $(DEMO_UTIL_OBJ) demo/demo.o libquirc.a
	$(CC) -o $@ $(DEMO_OBJ) $(DEMO_UTIL_OBJ) demo/demo.o libquirc.a $(LDFLAGS) -lm -ljpeg $(SDL_LIBS) -lSDL_gfx

quirc-demo-opencv: $(DEMO_UTIL_OBJ) demo/demo_opencv.o libquirc.a
	$(CXX) -o $@ $(DEMO_UTIL_OBJ) demo/demo_opencv.o libquirc.a $(LDFLAGS) -lm $(OPENCV_LIBS)

quirc-scanner: $(DEMO_OBJ) $(DEMO_UTIL_OBJ) demo/scanner.o libquirc.a
	$(CC) -o $@ $(DEMO_OBJ) $(DEMO_UTIL_OBJ) demo/scanner.o libquirc.a $(LDFLAGS) -lm -ljpeg

libquirc.a: $(LIB_OBJ)
	rm -f $@
	$(AR) rc $@ $(LIB_OBJ)
	ranlib $@

libquirc.$(LIB_SUFFIX): libquirc.$(VERSIONED_LIB_SUFFIX)
	ln -sf $< $@

libquirc.$(VERSIONED_LIB_SUFFIX): $(LIB_OBJ)
	$(CC) -shared -o $@ $(LIB_OBJ) $(LDFLAGS) -lm

.c.o:
	$(CC) $(QUIRC_CFLAGS) -o $@ -c $<

.SUFFIXES: .cxx
.cxx.o:
	$(CXX) $(QUIRC_CXXFLAGS) -o $@ -c $<

# Only these two objects need the SDL include flags; keeping them out of
# QUIRC_CFLAGS means the library and non-SDL tools build identically
# whether or not SDL is installed.
demo/demo.o: demo/demo.c
	$(CC) $(QUIRC_CFLAGS) $(SDL_CFLAGS) -o $@ -c $<

tests/inspect.o: tests/inspect.c
	$(CC) $(QUIRC_CFLAGS) $(SDL_CFLAGS) -o $@ -c $<

# Header dependencies
$(LIB_OBJ): lib/quirc.h lib/quirc_internal.h
demo/camera.o: demo/camera.h
demo/mjpeg.o: demo/mjpeg.h
demo/convert.o: demo/convert.h
demo/dthash.o: demo/dthash.h lib/quirc.h
demo/demoutil.o: demo/demoutil.h demo/dthash.h lib/quirc.h
demo/demo.o: demo/camera.h demo/mjpeg.h demo/convert.h demo/dthash.h \
	demo/demoutil.h lib/quirc.h
demo/scanner.o: demo/camera.h demo/mjpeg.h demo/convert.h demo/dthash.h \
	demo/demoutil.h lib/quirc.h
demo/demo_opencv.o: demo/camera.h demo/convert.h demo/dthash.h \
	demo/demoutil.h lib/quirc.h
tests/dbgutil.o: tests/dbgutil.h lib/quirc.h
tests/qrtest.o: tests/dbgutil.h lib/quirc.h
tests/inspect.o: tests/dbgutil.h lib/quirc.h lib/quirc_internal.h
tests/inspect_opencv.o: tests/dbgutil.h lib/quirc.h lib/quirc_internal.h
tests/unit/unit_tests.o: lib/quirc.h tests/unit/fixtures.h

install: libquirc.a libquirc.$(LIB_SUFFIX) quirc-demo quirc-scanner
	$(INSTALL) -d $(DESTDIR)$(PREFIX)/include $(DESTDIR)$(PREFIX)/lib \
		$(DESTDIR)$(PREFIX)/bin
	$(INSTALL) -m 0644 lib/quirc.h $(DESTDIR)$(PREFIX)/include
	$(INSTALL) -m 0644 libquirc.a $(DESTDIR)$(PREFIX)/lib
	$(INSTALL) -m 0755 libquirc.$(VERSIONED_LIB_SUFFIX) \
		$(DESTDIR)$(PREFIX)/lib
	ln -sf libquirc.$(VERSIONED_LIB_SUFFIX) \
		$(DESTDIR)$(PREFIX)/lib/libquirc.$(LIB_SUFFIX)
	$(INSTALL) -m 0755 quirc-demo $(DESTDIR)$(PREFIX)/bin
	$(INSTALL) -m 0755 quirc-scanner $(DESTDIR)$(PREFIX)/bin

uninstall:
	rm -f $(DESTDIR)$(PREFIX)/include/quirc.h
	rm -f $(DESTDIR)$(PREFIX)/lib/libquirc.$(LIB_SUFFIX)
	rm -f $(DESTDIR)$(PREFIX)/lib/libquirc.$(VERSIONED_LIB_SUFFIX)
	rm -f $(DESTDIR)$(PREFIX)/lib/libquirc.a
	rm -f $(DESTDIR)$(PREFIX)/bin/quirc-demo
	rm -f $(DESTDIR)$(PREFIX)/bin/quirc-demo-opencv
	rm -f $(DESTDIR)$(PREFIX)/bin/quirc-scanner

clean:
	rm -f */*.o
	rm -f */*/*.o
	rm -f */*.lo
	rm -f unit_tests
	rm -f check_corpus
	rm -f fuzz_decode fuzz_identify
	rm -f libquirc.a
	rm -f libquirc.$(LIB_SUFFIX)
	rm -f libquirc.$(VERSIONED_LIB_SUFFIX)
	rm -f qrtest
	rm -f inspect
	rm -f inspect-opencv
	rm -f quirc-demo
	rm -f quirc-demo-opencv
	rm -f quirc-scanner

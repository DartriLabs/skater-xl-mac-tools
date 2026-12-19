COMPILER := xcrun --sdk macosx clang++
FLAGS := -arch arm64 -mmacosx-version-min=11.0 -std=c++17 -fobjc-arc \
         -fvisibility=hidden -O2 -Wall -Wextra -Werror
FRAMEWORKS := -framework Foundation -framework GameController
LIB := build/libSkaterXLGameController.dylib
BRIDGE := SkaterXLGameController.mm SkaterXLGameController.h

.PHONY: all check test
all: $(LIB)

build:
	mkdir -p $@

$(LIB): $(BRIDGE) Makefile | build
	$(COMPILER) $(FLAGS) -dynamiclib $< $(FRAMEWORKS) -install_name @rpath/$(@F) -o $@

build/state-check: BridgeStateCheck.mm $(BRIDGE) Makefile | build
	$(COMPILER) $(FLAGS) $< $(FRAMEWORKS) -o $@

build/self-check: BridgeSelfCheck.mm SkaterXLGameController.h $(LIB) Makefile | build
	$(COMPILER) $(FLAGS) $< $(FRAMEWORKS) -Lbuild -lSkaterXLGameController \
		-Wl,-rpath,@executable_path -o $@

test: check
check: build/state-check build/self-check
	./build/state-check
	./build/self-check

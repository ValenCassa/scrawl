APP := build/Scrawl.app
INSTALL_DIR := $(HOME)/Applications

.PHONY: app install run dev clean

app:
	./scripts/bundle.sh

install: app
	mkdir -p "$(INSTALL_DIR)"
	-pkill -x Scrawl
	rm -rf "$(INSTALL_DIR)/Scrawl.app"
	cp -R "$(APP)" "$(INSTALL_DIR)/"
	open "$(INSTALL_DIR)/Scrawl.app"

run: app
	-pkill -x Scrawl
	open "$(APP)"

dev:
	swift run

clean:
	rm -rf .build build

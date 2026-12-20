.DEFAULT_GOAL := sync

HOMEBREW_PREFIX := /opt/homebrew

#= Bootstrap
#+ macOS ships GNU Make 3.81, which silently ignores .SHELLFLAGS, so
#+ recipes can't be made to stop on errors. `oneshell` arrived in the same
#+ release (3.82), so use it to detect support. If it's missing, install
#+ HomeBrew's make and hand it the original goals.
#! Everything up to the matching `else` must keep working under 3.81.
ifeq (,$(filter oneshell,$(.FEATURES)))

GMAKE := $(HOMEBREW_PREFIX)/bin/gmake

.DEFAULT_GOAL := bootstrap
.PHONY: bootstrap $(MAKECMDGOALS)
bootstrap: $(GMAKE)
	+@$(GMAKE) $(MAKECMDGOALS)
$(GMAKE):
	@HOMEBREW_NO_ASK=1 $(HOMEBREW_PREFIX)/bin/brew install make
$(filter-out bootstrap,$(MAKECMDGOALS)): bootstrap ; @:

else

BLACK   := \033[1;30m
RED     := \033[1;31m
GREEN   := \033[1;32m
YELLOW  := \033[1;33m
BLUE    := \033[1;34m
MAGENTA := \033[1;35m
CYAN    := \033[1;36m
ENDC    := \033[0m

SHELL       := $(shell command -v bash)
#= Fail Fast
#+ Abort a recipe line on the first failing command, including inside
#+ `;` chains and pipelines, and never keep a half-written target
#+ (the package-list caches below would otherwise be trusted next run).
#- Not covered: failures inside $(shell ...), or in the word list of a
#- `for` loop.
#+ Run those commands in the recipe and assign them first.
.SHELLFLAGS := -e -o pipefail -c
.DELETE_ON_ERROR:

black   = $(shell echo "$(BLACK)$(1)$(ENDC)")
red     = $(shell echo "$(RED)$(1)$(ENDC)")
green   = $(shell echo "$(GREEN)$(1)$(ENDC)")
yellow  = $(shell echo "$(YELLOW)$(1)$(ENDC)")
blue    = $(shell echo "$(BLUE)$(1)$(ENDC)")
magenta = $(shell echo "$(MAGENTA)$(1)$(ENDC)")
cyan    = $(shell echo "$(CYAN)$(1)$(ENDC)")

good  = $(shell echo "$(GREEN)$(1)$(ENDC)")
bad   = $(shell echo "$(RED)$(1)$(ENDC)")
ugly  = $(shell echo "$(UGLY)$(1)$(ENDC)")

luarocks_t = $(shell echo   "[$(CYAN)LuaRocks$(ENDC)]")
brew_t     = $(shell echo "[$(YELLOW)HomeBrew$(ENDC)]")
npm_t      = $(shell echo  "[$(GREEN)NdPkgMgr$(ENDC)]")

#+ brew prompts "Do you want to proceed with the installation? [y/n]"
#+ before installing/upgrading anything with its own dependencies. Fine
#+ interactively, but it hangs a `make` run non-interactively (e.g. CI,
#+ or this script piped/backgrounded). Ask mode has no non-interactive
#+ fallback, so disable it outright rather than papering over the hang.
export HOMEBREW_NO_ASK := 1
export NVIM_APPNAME=rakhsh
nvim := NVIM_APPNAME=rakhsh $(shell command -v nvim)

cache = $(shell mkdir -p /tmp/$(NVIM_APPNAME); echo "/tmp/rakhsh.$(1)")

ITERM2_PLIST    := $(HOME)/Library/Preferences/com.googlecode.iterm2.plist
ITERM2_DYN_PROF := $(HOME)/Library/Application Support/iTerm2/DynamicProfiles/rakhsh.json

#+ Teal (tl/cyan) pulls in compat53, which lags behind HomeBrew's default
#+ `lua` formula by a major version or two (no rocks for the new version
#+ yet). Pin the toolchain to a keg-only lua@X.Y formula that's actually
#+ supported; bump LUA_TEAL_VERSION once compat53 catches up or HomeBrew
#+ drops this formula.
#@ https://luarocks.org/modules/hishamhm/compat53
LUA_TEAL_VERSION := 5.4
LUA_TEAL_FORMULA := lua@$(LUA_TEAL_VERSION)
LUA_TEAL_PREFIX  := $(HOMEBREW_PREFIX)/opt/$(LUA_TEAL_FORMULA)
LUA_TEAL_BIN     := $(LUA_TEAL_PREFIX)/bin/lua$(LUA_TEAL_VERSION)
#+ luarocks itself is installed by this Makefile (see $(LUAROCKS_BIN)
#+ below), so `command -v luarocks` can't be resolved once at parse
#+ time the way $(brew) is: on a fresh machine that runs before luarocks
#+ exists and freezes `luarocks` to an empty string for the whole
#+ invocation, silently corrupting every recipe that uses it. Hardcode
#+ the path it's always installed to instead, same as jq/rsync below.
LUAROCKS_BIN     := $(HOMEBREW_PREFIX)/bin/luarocks
#+ Without an explicit --tree, luarocks deploys rocks under whatever
#+ --lua-dir prefix it's given (i.e. under lua@5.4's own keg) instead of
#+ the shared system tree everything else lives in, so tl/cyan would
#+ never land on PATH. Force it to the same tree HomeBrew's own luarocks
#+ build defaults to for the linked `lua`.
LUA_ROCKS_TREE   := $(HOMEBREW_PREFIX)

RAKHSH_CONFIG := $(shell NVIM_LOG_FILE=/dev/null $(nvim) --headless --clean +'lua io.stdout:write(vim.fn.stdpath("config"))' +qa)
RAKHSH_DATA   := $(shell NVIM_LOG_FILE=/dev/null $(nvim) --headless --clean +'lua io.stdout:write(vim.fn.stdpath("data"))'   +qa)
RAKHSH_STATE  := $(shell NVIM_LOG_FILE=/dev/null $(nvim) --headless --clean +'lua io.stdout:write(vim.fn.stdpath("state"))'  +qa)
RAKHSH_CACHE  := $(shell NVIM_LOG_FILE=/dev/null $(nvim) --headless --clean +'lua io.stdout:write(vim.fn.stdpath("cache"))'  +qa)
#- If nvim is missing these are empty, and make drops the config-install
#- rule while still reporting "Install complete".
ifeq (,$(and $(RAKHSH_CONFIG),$(RAKHSH_DATA),$(RAKHSH_STATE),$(RAKHSH_CACHE)))
$(error Could not get Rakhsh paths from nvim. Try: brew install neovim)
endif
RAKHSH_SOCKET := $(RAKHSH_STATE)/server.pipe
RAKHSH_LAZY   := $(RAKHSH_DATA)/lazy
RAKHSH_SPLASH := $(RAKHSH_DATA)/splash.txt
RAKHSH_ZSHRC  := $(HOME)/.zshrc.d/rakhsh.zsh

LUA_VERSION := 5.4

brew     := $(shell command -v brew || exit 2)
luarocks := $(LUAROCKS_BIN)
npm      := $(shell command -v npm || exit 1)
#+ macOS ships an ancient rsync (2.6.9, no --info/--prune-empty-dirs) at
#+ /usr/bin/rsync, earlier in PATH than HomeBrew's, so it silently shadows
#+ the modern one `brew install rsync` puts at $(HOMEBREW_PREFIX)/bin/rsync.
#- No fallback to system rsync here: it doesn't support the flags this
#- Makefile relies on, so falling back to it would just fail later anyway,
#- less legibly.
rsync    := $(HOMEBREW_PREFIX)/bin/rsync
#+ Recent macOS also bundles its own (older) jq at /usr/bin/jq, shadowing
#+ HomeBrew's, same as rsync above.
jq       := $(HOMEBREW_PREFIX)/bin/jq
tlchk    := $(shell command -v libexec/tlchk)

BREW_DIRTY     := $(call cache,BREW_DIRTY)
BREW_INSTALLED := $(call cache,BREW_INSTALLED)
BREW_OUTDATED  := $(call cache,BREW_OUTDATED)
${BREW_INSTALLED}:; @$(brew) list -q > $@
${BREW_OUTDATED}:; @$(brew) outdated -q > $@
define brew-install
	@if grep -Fqx $1 $(BREW_INSTALLED) 2>/dev/null; then\
	  if grep -Fqx $1 $(BREW_OUTDATED) 2>/dev/null; then\
	    printf "$(brew_t) Upgrading %s...\n" "$1";\
	    $(brew) upgrade $1;\
	    touch $(BREW_DIRTY);\
	  else\
	    printf "$(brew_t) %s...$(call good,GOOD)\n" "$1";\
	  fi;\
	else\
	  printf "$(brew_t) Installing %s...\n" "$1";\
	  $(brew) install $1;\
	  touch $(BREW_DIRTY);\
	fi
endef

BREWCASK_DIRTY     := $(call cache,BREWCASK_DIRTY)
BREWCASK_INSTALLED := $(call cache,BREWCASK_INSTALLED)
BREWCASK_OUTDATED  := $(call cache,BREWCASK_OUTDATED)
${BREWCASK_INSTALLED}:; @$(brew) list --casks > $@
${BREWCASK_OUTDATED}:; @$(brew) outdated --cask > $@
define brew-cask-install
	@$(brew) tap $1 >/dev/null 2>&1 || true;\
	if grep -Fqx $2 $(BREWCASK_INSTALLED) 2>/dev/null; then\
	  if grep -Fqx $2 $(BREWCASK_OUTDATED) 2>/dev/null; then\
	    printf "$(brew_t) Upgrading cask %s...\n" "$2";\
	    $(brew) upgrade --cask $2;\
	    touch $(BREWCASK_DIRTY);\
	  else\
	    printf "$(brew_t) cask %s...$(call good,GOOD)\n" "$2";\
	  fi;\
	else\
	  printf "$(brew_t) Installing cask %s...\n" "$2";\
	  $(brew) install --cask $2;\
	  touch $(BREWCASK_DIRTY);\
	fi
endef

LUAROCKS_DIRTY     := $(call cache,LUAROCKS_DIRTY)
LUAROCKS_INSTALLED := $(call cache,LUAROCKS_INSTALLED)
LUAROCKS_OUTDATED  := $(call cache,LUAROCKS_OUTDATED)
LUAROCKS_FLAGS     := --lua-dir=$(LUA_TEAL_PREFIX) --tree=$(LUA_ROCKS_TREE)
$(LUA_TEAL_BIN):
	@$(call brew-install,$(LUA_TEAL_FORMULA))
$(LUAROCKS_BIN):
	@$(call brew-install,luarocks)
${LUAROCKS_INSTALLED}: $(LUA_TEAL_BIN) $(LUAROCKS_BIN) Makefile
${LUAROCKS_INSTALLED}:; @$(luarocks) list --porcelain $(LUAROCKS_FLAGS) > $@
${LUAROCKS_OUTDATED}: $(LUA_TEAL_BIN) $(LUAROCKS_BIN) Makefile
${LUAROCKS_OUTDATED}:; @$(luarocks) list --outdated --porcelain $(LUAROCKS_FLAGS) > $@
#+ LuaRocks has no `upgrade` command: `install` fetches the latest version
#+ and replaces the old one.
#! Always pass LUAROCKS_FLAGS, or rocks can end up in ~/.luarocks.
define luarocks-install
	@if grep -q "^$1[[:space:]]" $(LUAROCKS_INSTALLED) 2>/dev/null; then\
	  if grep -q "^$1[[:space:]]" $(LUAROCKS_OUTDATED) 2>/dev/null; then\
	    printf "$(luarocks_t) Upgrading %s...\n" "$1";\
	    $(luarocks) install $1 $(LUAROCKS_FLAGS);\
	    touch $(LUAROCKS_DIRTY);\
	  else\
	    printf "$(luarocks_t) %s...$(call good,GOOD)\n" "$1";\
	  fi;\
	else\
	  printf "$(luarocks_t) Installing %s...\n" "$1";\
	  $(luarocks) install $1 $(LUAROCKS_FLAGS);\
	  touch $(LUAROCKS_DIRTY);\
	fi
endef

NPM_DIRTY     := $(call cache,NPM_DIRTY)
NPM_INSTALLED := $(call cache,NPM_INSTALLED)
NPM_OUTDATED  := $(call cache,NPM_OUTDATED)
${NPM_INSTALLED}:; @$(npm) list -g --depth=0 --parseable > $@
${NPM_OUTDATED}:; @$(npm) outdated -g --depth=0 --parseable > $@ || true
define npm-install
	@if grep -Fqw $1 $(NPM_INSTALLED) 2>/dev/null; then \
	  if grep -Fqw $1 $(NPM_OUTDATED) 2>/dev/null; then \
	    printf "$(npm_t) Upgrading %s...\n" "$1"; \
	    $(npm) install -g $1; \
	    touch $(NPM_DIRTY);\
	  else \
	    printf "$(npm_t) %s...$(call good,GOOD)\n" "$1"; \
	  fi; \
	else \
	  printf "$(npm_t) Installing %s...\n" "$1"; \
	  $(npm) install -g $1; \
	  touch $(NPM_DIRTY);\
	fi
endef

installed: $(BREW_INSTALLED) $(BREWCASK_INSTALLED) $(LUAROCKS_INSTALLED) $(NPM_INSTALLED)
.PHONY: installed

outdated: $(BREW_OUTDATED) $(BREWCASK_INSTALLED) $(LUAROCKS_OUTDATED) $(NPM_OUTDATED)
.PHONY: outdated

upgrade: dependencies
.PHONY: upgrade

################################################################################

post-install-cleanup = [ ! -e "$($(1)_DIRTY)" ] || rm -f "$($(1)_DIRTY)" "$($(1)_INSTALLED)" "$($(1)_OUTDATED)"

caches: /opt/homebrew/.git/HEAD
/tmp/.nonce: /opt/homebrew/.git/HEAD
	@$(call post-install-cleanup,BREW)
	@touch -r /opt/homebrew/.git/HEAD $@
/opt/homebrew/.git/HEAD:
.PHONY: caches

dependencies: caches installed outdated
	@#= NeoVim
	@$(call brew-install,coreutils)
	@$(call brew-install,neovim)
	@$(call brew-install,neovim-remote)
	@$(call brew-cask-install,homebrew/cask-fonts,font-jetbrains-mono-nerd-font)
	@$(call brew-cask-install,homebrew/cask-fonts,font-0xproto-nerd-font)
	@#= CLI
	@$(call brew-install,fd)
	@$(call brew-install,rsync)
	@$(call brew-install,ripgrep)
	@$(call brew-install,lsd)
	@$(call brew-install,bat)
	@$(call brew-install,jq)
	@#= Bash
	@$(call brew-install,bash-language-server)    #+ Bash LSP
	@#= Python
	@$(call npm-install,pyright)                  #+ Python LSP
	@#= C++
	@$(call brew-install,llvm)
	@#= Lua & Teal
	@#+ luarocks and its pinned lua@X.Y toolchain are installed by the
	@#+ LUAROCKS_BIN/LUA_TEAL_BIN file rules above (prerequisites of
	@#+ LUAROCKS_INSTALLED/OUTDATED), not here -- doing it again here too
	@#+ raced the package-list cache and made brew report a bogus "install"
	@#+ on every run of an already-installed formula.
	@$(call brew-install,lua@$(LUA_VERSION))
	@$(call brew-install,luarocks)
	@$(call luarocks-install,tl)
	@$(call luarocks-install,cyan)
	@$(call luarocks-install,teal-language-server)
	@$(call brew-install,lua-language-server)     #+ Lua LSP
	@#= Go
	@$(call brew-install,go)
	@#= Markdown
	@$(call brew-install,marksman)                #+ Python LSP
	@#= Internal
	@$(call post-install-cleanup,BREWCASK)
	@$(call post-install-cleanup,BREW)
	@$(call post-install-cleanup,LUAROCKS)
	@$(call post-install-cleanup,NPM)
.PHONY: dependencies

pre-validate: src/tl dependencies
	@mkdir -p $(RAKHSH_CACHE)
	@files=$$(rg src -g '*.tl' --files);\
	for f in $$files; do\
		printf "[$(call magenta,$@)] %s..." "$$f";\
		$(tlchk) -I$< "$$f" 2>$(RAKHSH_CACHE)/crash.log && echo -e "$(call green,PASS)" || {\
			echo -e "$(call red,FAIL)";\
			bat $(RAKHSH_CACHE)/crash.log;\
			exit 1;\
		};\
	done
.PHONY: pre-validate

extern: extern/teal-types/LICENSE
extern/teal-types:
	git submodule add https://github.com/teal-language/teal-types.git $@
extern/teal-types/LICENSE:
	git submodule update --init --recursive
.PHONY: extern

stage: extern pre-validate
	@rm -rf stage
	@mkdir -p stage
	@mkdir -p $(RAKHSH_CACHE)
	@printf "[$(call blue,$@)] %s..." "cyan[rx]";\
		cyan build --prune > $(RAKHSH_CACHE)/cyan.log 2>&1 && echo -e "$(call green,PASS)" || {\
			echo -e "$(call red,FAIL)";\
			bat $(RAKHSH_CACHE)/cyan.log;\
			exit 1;\
		}
	@printf "[$(call blue,$@)] %s..." "cyan[rx-louder]";\
		cd rx-louder && cyan build --prune > $(RAKHSH_CACHE)/cyan-louder.log 2>&1 && echo -e "$(call green,PASS)" || {\
			echo -e "$(call red,FAIL)";\
			bat $(RAKHSH_CACHE)/cyan-louder.log;\
			exit 1;\
		}
.PHONY: stage

iTerm2.regex:; @$(jq) -r '.Profiles[0]."Smart Selection Rules"[0].regex' "$(ITERM2_DYN_PROF)"
iTerm2:
	@echo -e "[$(call green,$@)]"
	@libexec/iTerm2-integ.py
.PHONY: iTerm2 iTerm2.regex

link:
	@mkdir -p ~/.zshrc.d/
	@ln -sf $(PWD)/dot.d/dot.zshrc $(RAKHSH_ZSHRC)
.PHONY: link

splash:
	@cat src/data/header.txt > $(RAKHSH_SPLASH)
	@cat src/data/message.txt | libexec/d >> $(RAKHSH_SPLASH)
	@cat src/data/support.txt >> $(RAKHSH_SPLASH)
.PHONY: splash

iTerm2.profile:
	@jq . "$(ITERM2_DYN_PROF)"
.PHONY: iTerm2.profile

$(RAKHSH_LAZY):
	@bin/rx
	@echo -e "[$(call green,$@)] Don't forget to set your iTerm2 profile to 'Rakhsh'"

install: $(RAKHSH_CONFIG) build iTerm2 $(RAKHSH_LAZY) link splash
	@echo -e "[$(call green,$@)] Don't forget to set your iTerm2 profile to \`Rakhsh\`"
	@echo -e "[$(call green,$@)] Install complete"
.PHONY: install

$(RAKHSH_CONFIG): stage
	@#rsync -ai --info=NAME0 --delete $</ $@/
	@$(rsync) -a --info=NAME0 --delete $</ $@/
	@mv $@/lua/init.lua $@/
	@mv $@/lua/after $@/
	@# Install Tree-sitter query overrides (rx-louder)
	@mkdir -p $(RAKHSH_DATA)/site/queries
	@rsync -a --info=NAME0 --prune-empty-dirs \
		--include "*/" --include "*.scm" --exclude "*" \
		src/queries/ $(RAKHSH_DATA)/site/queries/
	@ln -sf $(PWD)/bin/rx ~/bin/rx
.PHONY: $(RAKHSH_CONFIG)

#+ splash writes into $(RAKHSH_DATA), which nvim/lazy.nvim only create
#+ on first launch -- $(RAKHSH_LAZY) is what triggers that launch (via
#+ bin/rx). Without it here, `make` on a never-installed machine (sync
#+ is .DEFAULT_GOAL, so that's what bare `make` runs) fails with a raw
#+ "No such file or directory" from splash instead of bootstrapping.
sync: $(RAKHSH_CONFIG) $(RAKHSH_LAZY) link splash
	@echo -e "[$(call green,$@)]"
.PHONY: sync

purgeinstall: purge install
.PHONY: purgeinstall

reinstall: uninstall install
.PHONY: reinstall

unlink:; rm -f ~/.zshrc.d/rakhsh.zsh
.PHONY: unlink

uninstall: clean unlink
	rm -f "$(ITERM2_DYN_PROF)"
	rm -rf $(RAKHSH_CONFIG)
	rm -f ~/bin/rx
	@echo -e "[$(call black,$@)] Uninstall complete"
.PHONY: uninstall

purge: uninstall
	rm -rf $(RAKHSH_DATA)
	rm -rf $(RAKHSH_CONFIG)
	rm -rf $(RAKHSH_SOCKET)
	rm -rf $(RAKHSH_STATE)
	rm -rf $(RAKHSH_CACHE)
	rm -f $(RAKHSH_ZSHRC)
	@echo -e "[$(call black,$@)] Purge complete"
.PHONY: purge

clean:
	@echo -e "[$(call yellow,$@)]"
	rm -rf stage
	rm -rf rx-louder/lua
.PHONY: clean

################################################################################
# Internal/Development/Experimental

artifacts: ARTIFACTS := $(wildcard $(RAKHSH_CONFIG)) $(wildcard $(RAKHSH_DATA)) $(wildcard $(RAKHSH_STATE)) $(wildcard $(RAKHSH_CACHE)) $(wildcard $(RAKHSH_ZSHRC))
artifacts:
	@$(foreach d,$(ARTIFACTS),lsd -ld $d;)
	@[[ ! -e "$(ITERM2_DYN_PROF)" ]] || lsd -ld "$(ITERM2_DYN_PROF)"
.PHONY: artifacts

ls-files:
	@echo -e "[$(call magenta,$@:Teal)]"
	# Rakhsh IDE
	@lsd --tree src/tl
	# Local Plugins
	@lsd --tree rx-*
.PHONY: ls-files.user

ls-files.user:
	@echo -e "[$(call magenta,$@:Lua)]"
	@lsd --tree "$(RAKHSH_CONFIG)"
.PHONY: ls-files

killsocket: pid := $(shell lsof -t $(RAKHSH_SOCKET) 2>/dev/null)
killsocket:
	@echo -e "[$(call magenta,$@)]"
	kill -9 $(pid)
.PHONY: killsocket

fonts:
	sudo rm -rf /Library/Fonts/*Cache*
	sudo rm -rf /System/Library/Fonts/*Cache*
	rm -rf ~/Library/Fonts/*Cache*
	rm -rf ~/Library/Caches/com.apple.FontServices
	rm -rf ~/Library/Caches/com.apple.coretext*
	sudo rm -rf /Library/Caches/com.apple.FontServices*
	sudo rm -rf /Library/Caches/com.apple.coretext*
.PHONY: fonts

export PROPAGANDA := rakhsh 
export FIGLET_FONTDIR := /opt/homebrew/share/figlet/fonts/
figlet:; @$(foreach f,$(wildcard $(FIGLET_FONTDIR)*.flf),name=$(notdir $(f:%.flf=%));echo;echo "$$name";figlet -f $(f) $${PROPAGANDA:-$${name}};)
.PHONY: figlet

status: pid := $(shell lsof -t $(RAKHSH_SOCKET) 2>/dev/null)
status:
	@echo -e "[$(call magenta,$@)]"
	@printf "%-24s" "Socket:"
	@[ -e $(RAKHSH_SOCKET) ] && echo -e "$(call green,$(RAKHSH_SOCKET))" || echo -e "$(call black,$(RAKHSH_SOCKET))"
	@printf "%-24s" "PID:"
	@[ -n "$(pid)" ] && echo -e "$(call green,$(pid))" || echo -e "$(call black,000)"
	@printf "%-24s" "Buffers:"
	@n=0; [ ! -S $(RAKHSH_SOCKET) ] || n=$$(nvim --server $(RAKHSH_SOCKET) --headless --remote-expr "len(getbufinfo({'buflisted':1}))"); echo "$$n"
	@n=0; [ ! -S $(RAKHSH_SOCKET) ] || {\
		printf "%-24s" "Status:";\
		read -r f t u <<<$$(rx --status);\
		echo -ne "f:$(BLUE)$${f}$(ENDC)";\
		printf " ";\
		echo -ne "t:$(YELLOW)$${t}$(ENDC)";\
		printf " ";\
		echo -ne "u:$(BLACK)$${u}$(ENDC)";\
		echo;\
	}
.PHONY: status

endif

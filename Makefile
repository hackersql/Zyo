APP_NAME    := Zyo
APP         := build/$(APP_NAME).app
# 装在 ~/Library 的输入法在安全输入（Secure Input）打开时会被系统置灰，必须装到 /Library
INSTALL_DIR := /Library/Input Methods
OLD_INSTALL_DIR := $(HOME)/Library/Input Methods
LSREGISTER  := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# 雾凇拼音固定版本，升级时改这里后执行 make clean-vendor build
RIME_ICE_REV := da1fbe602e38f26db846fa10120ee64c2b0324c0
# 上面提交的时间，写进 Info.plist，在线更新词典时用来判断是否有新版本
RIME_ICE_DATE := 2026-10-05T13:37:01Z
RIME_ICE     := vendor/rime-ice
# 极点五笔 86（Apache-2.0）固定版本，升级方式同上
WUBI_REV     := 18a6016c3d08a20f713f8f8e1791a2e79e0be081
WUBI         := vendor/rime-wubi86
WUBI_FILES   := wubi86_jidian.schema.yaml wubi86_jidian.dict.yaml wubi86_jidian_extra.dict.yaml \
                wubi86_jidian_user.dict.yaml wubi86_jidian_user_hamster.dict.yaml pinyin_simp.dict.yaml pinyin_simp.schema.yaml
# 五笔 98（lotem/rime-wubi98，词典标注 GPLv3）
WUBI98_REV   := 0bc5b2b296f536d38ffe38381d37e5011da55e59
WUBI98       := vendor/rime-wubi98
# 新世纪五笔（byujiang/wubi06_rime，GPL-3.0）：只取词典，方案用 Resources/rime/wubi06.schema.yaml
WUBI06_REV   := fc1cedbb21cde3ca160ce291888fa70697720ab3
WUBI06       := vendor/rime-wubi06
# librime 官方发布版（依赖已静态链接，最低 macOS 10.15，universal）
LIBRIME_URL := https://github.com/rime/librime/releases/download/1.17.0/rime-33e7814-macOS-universal.tar.bz2
LIBRIME_SHA := 11d8dc663c6ec06d5ccb6111ba664a9e7b631b703ac6acd07cffbac664021850
LIBRIME     := vendor/librime-macos
# CRime 通过 pkg-config 找 vendor 里的 librime，不再依赖 Homebrew 安装
export PKG_CONFIG_PATH := $(CURDIR)/$(LIBRIME)/lib/pkgconfig

VERSION     := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)

.PHONY: build install restart uninstall log clean clean-vendor

$(RIME_ICE):
	mkdir -p vendor
	curl -sfL https://codeload.github.com/iDvel/rime-ice/tar.gz/$(RIME_ICE_REV) | tar xz -C vendor
	mv vendor/rime-ice-$(RIME_ICE_REV) $(RIME_ICE)

$(WUBI):
	mkdir -p vendor
	curl -sfL https://codeload.github.com/KyleBing/rime-wubi86-jidian/tar.gz/$(WUBI_REV) | tar xz -C vendor
	mv vendor/rime-wubi86-jidian-$(WUBI_REV) $(WUBI)

$(WUBI98):
	mkdir -p vendor
	curl -sfL https://codeload.github.com/lotem/rime-wubi98/tar.gz/$(WUBI98_REV) | tar xz -C vendor
	mv vendor/rime-wubi98-$(WUBI98_REV) $(WUBI98)

$(WUBI06):
	mkdir -p vendor
	curl -sfL https://codeload.github.com/byujiang/wubi06_rime/tar.gz/$(WUBI06_REV) | tar xz -C vendor
	mv vendor/wubi06_rime-$(WUBI06_REV) $(WUBI06)
	@# 上游 .gitattributes 让 tar 包不含 LICENSE，单独下载
	curl -sfL https://raw.githubusercontent.com/byujiang/wubi06_rime/$(WUBI06_REV)/LICENSE -o $(WUBI06)/LICENSE

$(LIBRIME):
	mkdir -p vendor
	curl -sfL $(LIBRIME_URL) -o $@.tar.bz2
	echo "$(LIBRIME_SHA)  $@.tar.bz2" | shasum -a 256 -c -
	rm -rf $@.tmp && mkdir -p $@.tmp && tar xjf $@.tar.bz2 -C $@.tmp
	mv $@.tmp/dist $@ && rm -rf $@.tmp $@.tar.bz2
	@# 官方包里的 rime.pc 指向 CI 构建路径，改成本地 vendor 路径
	sed -i '' \
		-e 's|^prefix=.*|prefix=$(CURDIR)/$(LIBRIME)|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' \
		-e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' \
		$(LIBRIME)/lib/pkgconfig/rime.pc

build: $(RIME_ICE) $(WUBI) $(WUBI98) $(WUBI06) $(LIBRIME)
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/release/$(APP_NAME) $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	/usr/libexec/PlistBuddy -c "Add :ZyoDictionaryDate string $(RIME_ICE_DATE)" $(APP)/Contents/Info.plist
	cp Resources/icon.tiff Resources/AppIcon.icns Resources/rime/default.custom.yaml $(APP)/Contents/Resources/
	cp LICENSE THIRD_PARTY_LICENSES.md $(APP)/Contents/Resources/
	cp -R Resources/en.lproj Resources/zh-Hans.lproj $(APP)/Contents/Resources/
	rsync -a --exclude others --exclude build --exclude '*.md' --exclude '.*' \
		--exclude squirrel.yaml --exclude weasel.yaml --exclude t9.schema.yaml --exclude recipe.yaml \
		$(RIME_ICE)/ $(APP)/Contents/Resources/rime-data/
	cp $(addprefix $(WUBI)/,$(WUBI_FILES)) $(APP)/Contents/Resources/rime-data/
	cp $(WUBI)/LICENSE $(APP)/Contents/Resources/rime-data/wubi86_jidian.LICENSE
	@# 去掉反查提示「〔拼音〕」，否则会出现在 marked text 里，与五笔 86 保持一致
	sed '/^  tips:/d' $(WUBI98)/wubi98.schema.yaml > $(APP)/Contents/Resources/rime-data/wubi98.schema.yaml
	cp $(WUBI98)/wubi98.dict.yaml $(APP)/Contents/Resources/rime-data/
	cp $(WUBI06)/dicts/wubi06.dict.yaml Resources/rime/wubi06.schema.yaml $(APP)/Contents/Resources/rime-data/
	cp $(WUBI06)/LICENSE $(APP)/Contents/Resources/rime-data/wubi06.LICENSE
	@# 把 librime 及其插件打进 App，改成 @rpath 引用并重新签名
	Scripts/bundle_dylibs.sh $(APP) $(LIBRIME)/lib

install: build
	-killall $(APP_NAME) 2>/dev/null
	sudo rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	sudo mkdir -p "$(INSTALL_DIR)"
	sudo cp -R $(APP) "$(INSTALL_DIR)/"
	rm -rf "$(OLD_INSTALL_DIR)/$(APP_NAME).app"
	@# 卸载后再装到同一路径时 LaunchServices 仍记着 App 已删除，系统启动不了字游，重新登记
	$(LSREGISTER) -f "$(INSTALL_DIR)/$(APP_NAME).app"
	swift Scripts/register.swift "$(INSTALL_DIR)/$(APP_NAME).app"
	@# 预先编译词库，首次切换到输入法时无需等待部署
	"$(INSTALL_DIR)/$(APP_NAME).app/Contents/MacOS/$(APP_NAME)" --deploy

# 重装后重启输入法并校验进程加载的是新二进制（详见 Scripts/restart.sh）
restart:
	Scripts/restart.sh

uninstall:
	-killall $(APP_NAME) 2>/dev/null
	sudo rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	rm -rf "$(OLD_INSTALL_DIR)/$(APP_NAME).app"

log:
	log stream --level debug --predicate 'subsystem == "com.owen.inputmethod.Zyo"'

clean:
	rm -rf .build build

clean-vendor:
	rm -rf vendor

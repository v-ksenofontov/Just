all : clean test

docs : playground html

test:
	swift test

# without network tests (tag `network`)
test-offline:
	JUST_SKIP_NETWORK=1 swift test

playground:
	@mkdir -p Docs/QuickStart.playground/Sources
	@cp Sources/Just/Just.swift Docs/QuickStart.playground/Sources/Just.swift
	cd ./Docs && zip -r -X QuickStart.zip QuickStart.playground/*

html :
	@docco -L Docs/docco.json -l linear -o Docs/html Docs/QuickStart.playground/Contents.swift
	mv Docs/html/Docs/QuickStart.playground/Contents.html Docs/html/QuickStart.html

clean :
	@rm -rf .build

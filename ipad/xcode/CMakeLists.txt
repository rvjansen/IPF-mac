cmake_minimum_required(VERSION 3.22)
project(crxview LANGUAGES Swift)
set(root "${CMAKE_CURRENT_SOURCE_DIR}/../..")
set(viewer "${root}/macos/viewer")
set(device "${root}/build/device")
set(guide "${device}/crxview.app/README.inf")
set_source_files_properties("${guide}" ../Assets.xcassets PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
add_executable(crxview MACOSX_BUNDLE ../Reader.swift ../Assets.xcassets
    "${viewer}/Book.swift" "${viewer}/Bitmap.swift" "${viewer}/Page.swift"
    "${viewer}/MarkdownPage.swift" "${viewer}/DjVuPage.swift" "${guide}")
target_link_libraries(crxview PRIVATE "${device}/mobile/crexx-vm/librxlean.a"
    "-framework Network" "-framework Security" "-framework CoreFoundation" iconv z)
set_target_properties(crxview PROPERTIES
    MACOSX_BUNDLE_INFO_PLIST "${root}/ipad/Info.plist"
    XCODE_GENERATE_SCHEME YES
    XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME AppIcon
    XCODE_ATTRIBUTE_SWIFT_VERSION 5.0
    XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER "${root}/crexx/inf.h"
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER org.crexx.crxview.ipadtest
    XCODE_ATTRIBUTE_DEVELOPMENT_TEAM "${TEAM}"
    XCODE_ATTRIBUTE_CODE_SIGN_STYLE Automatic
    XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY "Apple Development")

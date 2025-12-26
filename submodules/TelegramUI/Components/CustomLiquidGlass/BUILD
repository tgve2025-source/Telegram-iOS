load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

load(
    "@build_bazel_rules_apple//apple:resources.bzl",
    "apple_resource_bundle",
    "apple_resource_group",
)
load("//build-system/bazel-utils:plist_fragment.bzl",
    "plist_fragment",
)

filegroup(
    name = "CustomLiquidGlassMetalSources",
    srcs = glob([
        "Metal/**/*.metal",
    ]),
    visibility = ["//visibility:public"],
)

plist_fragment(
    name = "CustomLiquidGlassMetalSourcesBundleInfoPlist",
    extension = "plist",
    template =
    """
    <key>CFBundleIdentifier</key>
    <string>org.telegram.CustomLiquidGlassMetalSources</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleName</key>
    <string>CustomLiquidGlass</string>
    """
)

apple_resource_bundle(
    name = "CustomLiquidGlassMetalSourcesBundle",
    infoplists = [
        ":CustomLiquidGlassMetalSourcesBundleInfoPlist",
    ],
    resources = [
        ":CustomLiquidGlassMetalSources",
    ],
)

swift_library(
    name = "CustomLiquidGlass",
    module_name = "CustomLiquidGlass",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    data = [
        ":CustomLiquidGlassMetalSourcesBundle",
    ],
    deps = [
    ],
    visibility = [
        "//visibility:public",
    ],
)

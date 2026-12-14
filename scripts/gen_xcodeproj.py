#!/usr/bin/env python3
import hashlib, os, glob

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PROJ = os.path.join(ROOT, "Petalfile.xcodeproj")

def uid(name):
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()

def swift_files(rel):
    return sorted(os.path.basename(p) for p in glob.glob(os.path.join(ROOT, rel, "*.swift")))

core = swift_files("Sources/PetalCore")
app = swift_files("Sources/Petalfile")
tests = swift_files("Tests/PetalCoreTests")

objs = []
def add(section, text):
    objs.append((section, text))

PROJECT = uid("project")
MAIN_GROUP, SRC_GROUP, CORE_GROUP, APP_GROUP = uid("g.main"), uid("g.sources"), uid("g.core"), uid("g.app")
TESTS_GROUP, TESTS_SUB, RES_GROUP, PROD_GROUP = uid("g.tests"), uid("g.testssub"), uid("g.res"), uid("g.products")
FW_GROUP = uid("g.frameworks")

T_CORE, T_APP, T_TEST = uid("t.core"), uid("t.app"), uid("t.test")
P_CORE, P_APP, P_TEST = uid("p.core"), uid("p.app"), uid("p.test")
CL_PROJ, CL_CORE, CL_APP, CL_TEST = uid("cl.proj"), uid("cl.core"), uid("cl.app"), uid("cl.test")

def fref(key, name, ftype):
    add("PBXFileReference", f'\t\t{uid(key)} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; path = "{name}"; sourceTree = "<group>"; }};')

def bfile(key, name, ref, phase, attrs=None):
    s = f'\t\t{uid(key)} /* {name} in {phase} */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */;'
    if attrs:
        s += f' settings = {{ATTRIBUTES = ({attrs}); }};'
    add("PBXBuildFile", s + " };")

for f in core:
    fref("core/" + f, f, "sourcecode.swift"); bfile("bf.core/" + f, f, uid("core/" + f), "Sources")
for f in app:
    fref("app/" + f, f, "sourcecode.swift"); bfile("bf.app/" + f, f, uid("app/" + f), "Sources")
for f in tests:
    fref("test/" + f, f, "sourcecode.swift"); bfile("bf.test/" + f, f, uid("test/" + f), "Sources")
fref("res/Info.plist", "Info.plist", "text.plist.xml")
fref("res/ent", "Petalfile.entitlements", "text.plist.entitlements")
fref("res/strings", "Localizable.xcstrings", "text.json.xcstrings")
HAS_ASSETS = os.path.isdir(os.path.join(ROOT, "Resources", "Assets.xcassets"))
if HAS_ASSETS:
    fref("res/assets", "Assets.xcassets", "folder.assetcatalog")
    bfile("bf.app.assets", "Assets.xcassets", uid("res/assets"), "Resources")
bfile("bf.app.strings", "Localizable.xcstrings", uid("res/strings"), "Resources")

add("PBXFileReference", f'\t\t{uid("prod.core")} /* PetalCore.framework */ = {{isa = PBXFileReference; explicitFileType = wrapper.framework; includeInIndex = 0; path = PetalCore.framework; sourceTree = BUILT_PRODUCTS_DIR; }};')
add("PBXFileReference", f'\t\t{uid("prod.app")} /* Petalfile.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Petalfile.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
add("PBXFileReference", f'\t\t{uid("prod.test")} /* PetalCoreTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = PetalCoreTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};')

add("PBXFileReference", f'\t\t{uid("sys.appintents")} /* AppIntents.framework */ = {{isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = AppIntents.framework; path = System/Library/Frameworks/AppIntents.framework; sourceTree = SDKROOT; }};')
bfile("bf.app.appintents", "AppIntents.framework", uid("sys.appintents"), "Frameworks")
bfile("bf.app.link", "PetalCore.framework", uid("prod.core"), "Frameworks")
bfile("bf.app.embed", "PetalCore.framework", uid("prod.core"), "Embed Frameworks", "CodeSignOnCopy, RemoveHeadersOnCopy, ")
bfile("bf.test.link", "PetalCore.framework", uid("prod.core"), "Frameworks")

def group(gid, name, path, children, source="<group>"):
    kids = "\n".join(f"\t\t\t\t{c} /* {n} */," for c, n in children)
    p = f'path = "{path}"; ' if path else ""
    nm = f'name = "{name}"; ' if name and not path else ""
    add("PBXGroup", f'\t\t{gid} /* {name} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{kids}\n\t\t\t);\n\t\t\t{p}{nm}sourceTree = "<group>";\n\t\t}};')

group(CORE_GROUP, "PetalCore", "PetalCore", [(uid("core/" + f), f) for f in core])
group(APP_GROUP, "Petalfile", "Petalfile", [(uid("app/" + f), f) for f in app])
group(SRC_GROUP, "Sources", "Sources", [(CORE_GROUP, "PetalCore"), (APP_GROUP, "Petalfile")])
group(TESTS_SUB, "PetalCoreTests", "PetalCoreTests", [(uid("test/" + f), f) for f in tests])
group(TESTS_GROUP, "Tests", "Tests", [(TESTS_SUB, "PetalCoreTests")])
group(RES_GROUP, "Resources", "Resources", [(uid("res/Info.plist"), "Info.plist"), (uid("res/ent"), "Petalfile.entitlements"), (uid("res/strings"), "Localizable.xcstrings")] + ([(uid("res/assets"), "Assets.xcassets")] if HAS_ASSETS else []))
group(FW_GROUP, "Frameworks", None, [(uid("sys.appintents"), "AppIntents.framework")])
group(PROD_GROUP, "Products", None, [(uid("prod.core"), "PetalCore.framework"), (uid("prod.app"), "Petalfile.app"), (uid("prod.test"), "PetalCoreTests.xctest")])
group(MAIN_GROUP, "", None, [(SRC_GROUP, "Sources"), (TESTS_GROUP, "Tests"), (RES_GROUP, "Resources"), (FW_GROUP, "Frameworks"), (PROD_GROUP, "Products")])

def phase(kind, key, files, extra=""):
    fl = "\n".join(f"\t\t\t\t{uid(k)} /* {n} */," for k, n in files)
    add(kind, f'\t\t{uid(key)} /* {kind[3:-5] if kind.endswith("BuildPhase") else kind} */ = {{\n\t\t\tisa = {kind};\n\t\t\tbuildActionMask = 2147483647;\n{extra}\t\t\tfiles = (\n{fl}\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};')

phase("PBXSourcesBuildPhase", "ph.core.src", [("bf.core/" + f, f) for f in core])
phase("PBXFrameworksBuildPhase", "ph.core.fw", [])
phase("PBXSourcesBuildPhase", "ph.app.src", [("bf.app/" + f, f) for f in app])
phase("PBXFrameworksBuildPhase", "ph.app.fw", [("bf.app.link", "PetalCore.framework"), ("bf.app.appintents", "AppIntents.framework")])
phase("PBXResourcesBuildPhase", "ph.app.res", [("bf.app.strings", "Localizable.xcstrings")] + ([("bf.app.assets", "Assets.xcassets")] if HAS_ASSETS else []))
phase("PBXCopyFilesBuildPhase", "ph.app.embed", [("bf.app.embed", "PetalCore.framework")], '\t\t\tdstPath = "";\n\t\t\tdstSubfolderSpec = 10;\n')
phase("PBXSourcesBuildPhase", "ph.test.src", [("bf.test/" + f, f) for f in tests])
phase("PBXFrameworksBuildPhase", "ph.test.fw", [("bf.test.link", "PetalCore.framework")])

for key, name in [("app", "PetalCore"), ("test", "PetalCore")]:
    add("PBXContainerItemProxy", f'\t\t{uid("proxy."+key)} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = {PROJECT} /* Project object */;\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {T_CORE};\n\t\t\tremoteInfo = PetalCore;\n\t\t}};')
    add("PBXTargetDependency", f'\t\t{uid("dep."+key)} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {T_CORE} /* PetalCore */;\n\t\t\ttargetProxy = {uid("proxy."+key)} /* PBXContainerItemProxy */;\n\t\t}};')

def target(tid, name, ptype, product, pref, cl, phases, deps, pname):
    ph = "\n".join(f"\t\t\t\t{uid(p)} /* {n} */," for p, n in phases)
    dp = "\n".join(f"\t\t\t\t{uid(d)} /* PBXTargetDependency */," for d in deps)
    add("PBXNativeTarget", f'\t\t{tid} /* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {cl};\n\t\t\tbuildPhases = (\n{ph}\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n{dp}\n\t\t\t);\n\t\t\tname = {name};\n\t\t\tproductName = {pname};\n\t\t\tproductReference = {pref} /* {product} */;\n\t\t\tproductType = "{ptype}";\n\t\t}};')

target(T_CORE, "PetalCore", "com.apple.product-type.framework", "PetalCore.framework", uid("prod.core"), CL_CORE,
       [("ph.core.src", "Sources"), ("ph.core.fw", "Frameworks")], [], "PetalCore")
target(T_APP, "Petalfile", "com.apple.product-type.application", "Petalfile.app", uid("prod.app"), CL_APP,
       [("ph.app.src", "Sources"), ("ph.app.fw", "Frameworks"), ("ph.app.res", "Resources"), ("ph.app.embed", "Embed Frameworks")], ["dep.app"], "Petalfile")
target(T_TEST, "PetalCoreTests", "com.apple.product-type.bundle.unit-test", "PetalCoreTests.xctest", uid("prod.test"), CL_TEST,
       [("ph.test.src", "Sources"), ("ph.test.fw", "Frameworks")], ["dep.test"], "PetalCoreTests")

add("PBXProject", f'''\t\t{PROJECT} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 2600;
\t\t\t\tLastUpgradeCheck = 2600;
\t\t\t}};
\t\t\tbuildConfigurationList = {CL_PROJ};
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t\tes,
\t\t\t\tde,
\t\t\t\tja,
\t\t\t\thi,
\t\t\t);
\t\t\tmainGroup = {MAIN_GROUP};
\t\t\tproductRefGroup = {PROD_GROUP} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{T_APP} /* Petalfile */,
\t\t\t\t{T_CORE} /* PetalCore */,
\t\t\t\t{T_TEST} /* PetalCoreTests */,
\t\t\t);
\t\t}};''')

def settings(d):
    lines = []
    for k in sorted(d):
        v = d[k]
        if isinstance(v, list):
            v = "(\n" + "".join(f'\t\t\t\t\t"{x}",\n' for x in v) + "\t\t\t\t)"
        else:
            v = f'"{v}"' if any(c in str(v) for c in ' $()@<>-/,') or str(v) == "" else str(v)
        lines.append(f"\t\t\t\t{k} = {v};")
    return "\n".join(lines)

def config(key, name, d):
    add("XCBuildConfiguration", f'\t\t{uid(key)} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n{settings(d)}\n\t\t\t}};\n\t\t\tname = {name};\n\t\t}};')

base = {"ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "MACOSX_DEPLOYMENT_TARGET": "26.0", "SDKROOT": "macosx",
        "SWIFT_VERSION": "5.0", "ENABLE_USER_SCRIPT_SANDBOXING": "NO", "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "0.1.0",
        "CODE_SIGN_IDENTITY": "-", "CODE_SIGN_STYLE": "Manual", "DEVELOPMENT_TEAM": "", "COMBINE_ATTRIBUTES": "NO"}
config("cfg.proj.debug", "Debug", {**base, "ONLY_ACTIVE_ARCH": "YES", "ENABLE_TESTABILITY": "YES", "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
       "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG", "DEBUG_INFORMATION_FORMAT": "dwarf", "GCC_OPTIMIZATION_LEVEL": "0"})
config("cfg.proj.release", "Release", {**base, "SWIFT_OPTIMIZATION_LEVEL": "-O", "SWIFT_COMPILATION_MODE": "wholemodule",
       "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "VALIDATE_PRODUCT": "YES"})

core_s = {"PRODUCT_NAME": "PetalCore", "PRODUCT_BUNDLE_IDENTIFIER": "xyz.youval.petalcore", "DEFINES_MODULE": "YES", "GENERATE_INFOPLIST_FILE": "YES",
          "SKIP_INSTALL": "YES", "INSTALL_PATH": "$(LOCAL_LIBRARY_DIR)/Frameworks", "DYLIB_INSTALL_NAME_BASE": "@rpath",
          "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks", "@loader_path/Frameworks"], "ENABLE_MODULE_VERIFIER": "NO"}
config("cfg.core.debug", "Debug", core_s); config("cfg.core.release", "Release", core_s)

app_s = {"PRODUCT_NAME": "Petalfile", "PRODUCT_BUNDLE_IDENTIFIER": "xyz.youval.petalfile", "INFOPLIST_FILE": "Resources/Info.plist",
         "GENERATE_INFOPLIST_FILE": "NO", "CODE_SIGN_ENTITLEMENTS": "Resources/Petalfile.entitlements", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon" if HAS_ASSETS else "",
         "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"], "COMBINE_HIDPI_IMAGES": "YES"}
config("cfg.app.debug", "Debug", {**app_s, "ENABLE_HARDENED_RUNTIME": "NO"})
config("cfg.app.release", "Release", {**app_s, "ENABLE_HARDENED_RUNTIME": "YES"})

test_s = {"PRODUCT_NAME": "PetalCoreTests", "PRODUCT_BUNDLE_IDENTIFIER": "xyz.youval.petalcoretests", "GENERATE_INFOPLIST_FILE": "YES",
          "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks", "@loader_path/../Frameworks", "$(BUILT_PRODUCTS_DIR)"],
          "FRAMEWORK_SEARCH_PATHS": ["$(inherited)", "$(BUILT_PRODUCTS_DIR)"]}
config("cfg.test.debug", "Debug", test_s); config("cfg.test.release", "Release", test_s)

def clist(key, name, kind, a, b):
    add("XCConfigurationList", f'\t\t{key} /* Build configuration list for {kind} "{name}" */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{uid(a)} /* Debug */,\n\t\t\t\t{uid(b)} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};')
clist(CL_PROJ, "Petalfile", "PBXProject", "cfg.proj.debug", "cfg.proj.release")
clist(CL_CORE, "PetalCore", "PBXNativeTarget", "cfg.core.debug", "cfg.core.release")
clist(CL_APP, "Petalfile", "PBXNativeTarget", "cfg.app.debug", "cfg.app.release")
clist(CL_TEST, "PetalCoreTests", "PBXNativeTarget", "cfg.test.debug", "cfg.test.release")

order = ["PBXBuildFile", "PBXContainerItemProxy", "PBXCopyFilesBuildPhase", "PBXFileReference", "PBXFrameworksBuildPhase", "PBXGroup",
         "PBXNativeTarget", "PBXProject", "PBXResourcesBuildPhase", "PBXSourcesBuildPhase", "PBXTargetDependency", "XCBuildConfiguration", "XCConfigurationList"]
out = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n"
for sec in order:
    items = [t for s, t in objs if s == sec]
    if not items: continue
    out += f"\n/* Begin {sec} section */\n" + "\n".join(items) + f"\n/* End {sec} section */\n"
out += f"\t}};\n\trootObject = {PROJECT} /* Project object */;\n}}\n"
os.makedirs(PROJ, exist_ok=True)
open(os.path.join(PROJ, "project.pbxproj"), "w").write(out)

def bref(tid, name, prod):
    return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{tid}" BuildableName="{prod}" BlueprintName="{name}" ReferencedContainer="container:Petalfile.xcodeproj"></BuildableReference>'
scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2600" version="1.7">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            {bref(T_APP, "Petalfile", "Petalfile.app")}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
      <Testables>
         <TestableReference skipped="NO">
            {bref(T_TEST, "PetalCoreTests", "PetalCoreTests.xctest")}
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {bref(T_APP, "Petalfile", "Petalfile.app")}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {bref(T_APP, "Petalfile", "Petalfile.app")}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"></ArchiveAction>
</Scheme>
'''
sd = os.path.join(PROJ, "xcshareddata", "xcschemes")
os.makedirs(sd, exist_ok=True)
open(os.path.join(sd, "Petalfile.xcscheme"), "w").write(scheme)
print("generated", len(core), "core,", len(app), "app,", len(tests), "test files")

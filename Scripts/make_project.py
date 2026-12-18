#!/usr/bin/env python3
"""Regenerate the checked-in Xcode project with Python 3 only (no XcodeGen)."""
from pathlib import Path
import hashlib, json, plistlib
root = Path(__file__).resolve().parents[1]
project = root / 'TrentoMove.xcodeproj'
project.mkdir(exist_ok=True)
objects = {}
def ident(name): return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
def ref(name): return ident(name)
def obj(key, isa, **fields):
    objects[ident(key)] = {'isa': isa, **fields}; return ident(key)
def q(value):
    if isinstance(value, dict): return '{ ' + ' '.join(str(k)+' = '+q(v)+';' for k,v in value.items()) + ' }'
    if isinstance(value, list): return '(' + ', '.join(q(v) for v in value) + ')'
    if isinstance(value, int): return str(value)
    return json.dumps(str(value),ensure_ascii=False)
sources = sorted((root/'App').glob('*.swift'))
source_refs=[]; source_build=[]
for p in sources:
    key='file:'+p.name
    source_refs.append(obj(key,'PBXFileReference',lastKnownFileType='sourcecode.swift',path='App/'+p.name,sourceTree='<group>'))
    source_build.append(obj('build:'+p.name,'PBXBuildFile',fileRef=ref(key)))
resource_refs=[]; resource_build=[]
for name,typ in [('urban-seed.zip','archive.zip'),('PrivacyInfo.xcprivacy','text.xml'),('Assets.xcassets','folder.assetcatalog')]:
    resource_refs.append(obj('resource:'+name,'PBXFileReference',lastKnownFileType=typ,path='App/Resources/'+name,sourceTree='<group>'))
    resource_build.append(obj('resourcebuild:'+name,'PBXBuildFile',fileRef=ref('resource:'+name)))
for name in ['LICENSE', 'Docs/ZIPFoundation-LICENSE.txt']:
    resource_refs.append(obj('resource:'+name,'PBXFileReference',lastKnownFileType='text',path=name,sourceTree='<group>'))
    resource_build.append(obj('resourcebuild:'+name,'PBXBuildFile',fileRef=ref('resource:'+name)))
info = obj('info','PBXFileReference',lastKnownFileType='text.plist.xml',path='App/Info.plist',sourceTree='<group>')
product = obj('app','PBXFileReference',explicitFileType='wrapper.application',includeInIndex=0,path='TrentoMove.app',sourceTree='BUILT_PRODUCTS_DIR')
products = obj('products','PBXGroup',children=[product],name='Products',sourceTree='<group>')
main = obj('main','PBXGroup',children=source_refs+resource_refs+[info,products],sourceTree='<group>')
local=obj('localPackage','XCLocalSwiftPackageReference',relativePath='TransitCore')
remote=obj('remotePackage','XCRemoteSwiftPackageReference',repositoryURL='https://github.com/weichsel/ZIPFoundation.git',requirement={'kind':'exactVersion','version':'0.9.19'})
core = obj('coreProduct','XCSwiftPackageProductDependency',package=local,productName='TransitCore')
zipproduct = obj('zipProduct','XCSwiftPackageProductDependency',package=remote,productName='ZIPFoundation')
frameworks=[]
for name,productref in [('core',core),('zip',zipproduct)]: frameworks.append(obj('framework:'+name,'PBXBuildFile',productRef=productref))
sphase=obj('sources','PBXSourcesBuildPhase',buildActionMask=2147483647,files=source_build,runOnlyForDeploymentPostprocessing=0)
rphase=obj('resources','PBXResourcesBuildPhase',buildActionMask=2147483647,files=resource_build,runOnlyForDeploymentPostprocessing=0)
fphase=obj('frameworks','PBXFrameworksBuildPhase',buildActionMask=2147483647,files=frameworks,runOnlyForDeploymentPostprocessing=0)
project_configs=[]; target_configs=[]
for kind in ['Debug','Release']:
    common={'IPHONEOS_DEPLOYMENT_TARGET':'17.0','SDKROOT':'iphoneos','SWIFT_VERSION':'5.0','CLANG_ENABLE_MODULES':'YES', 'GCC_C_LANGUAGE_STANDARD':'gnu17', 'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if kind=='Debug' else '-O', 'ENABLE_TESTABILITY':'YES' if kind=='Debug' else 'NO','DEBUG_INFORMATION_FORMAT':'dwarf' if kind=='Debug' else 'dwarf-with-dsym'}
    if kind=='Debug': common['SWIFT_ACTIVE_COMPILATION_CONDITIONS']='DEBUG'
    project_configs.append(obj('projconfig:'+kind,'XCBuildConfiguration',buildSettings=common,name=kind))
    targetsettings={'PRODUCT_BUNDLE_IDENTIFIER':'it.giacomodaltoso.TrentoMove','PRODUCT_NAME':'$(TARGET_NAME)','CODE_SIGN_STYLE':'Automatic','GENERATE_INFOPLIST_FILE':'YES','INFOPLIST_FILE':'App/Info.plist','TARGETED_DEVICE_FAMILY':'1','SUPPORTED_PLATFORMS':'iphoneos iphonesimulator','SUPPORTS_MACCATALYST':'NO','CURRENT_PROJECT_VERSION':'10','MARKETING_VERSION':'0.5.0','ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon'}
    target_configs.append(obj('targetconfig:'+kind,'XCBuildConfiguration',buildSettings=targetsettings,name=kind))
pc=obj('projconfigs','XCConfigurationList',buildConfigurations=project_configs,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
tc=obj('targetconfigs','XCConfigurationList',buildConfigurations=target_configs,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
target=obj('target','PBXNativeTarget',buildConfigurationList=tc,buildPhases=[sphase,fphase,rphase],buildRules=[],dependencies=[],name='TrentoMove',packageProductDependencies=[core,zipproduct],productName='TrentoMove',productReference=product,productType='com.apple.product-type.application')
obj('project','PBXProject',attributes={'BuildIndependentTargetsInParallel':'YES','LastUpgradeCheck':'1600','TargetAttributes':{target:{'CreatedOnToolsVersion':'16.0'}}},buildConfigurationList=pc,compatibilityVersion='Xcode 14.0',developmentRegion='it',hasScannedForEncodings=0,knownRegions=['it','en','Base'],mainGroup=main,packageReferences=[local,remote],productRefGroup=products,projectDirPath='',projectRoot='',targets=[target])
text='// !$*UTF8*$!\n'+q({'archiveVersion':1,'classes':{},'objectVersion':56,'objects':objects,'rootObject':ref('project')})+'\n'
(project/'project.pbxproj').write_text(text)
scheme_dir=project/'xcshareddata'/'xcschemes'; scheme_dir.mkdir(parents=True,exist_ok=True)
(scheme_dir/'TrentoMove.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="TrentoMove.app" BlueprintName="TrentoMove" ReferencedContainer="container:TrentoMove.xcodeproj"/></BuildActionEntry></BuildActionEntries></BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"/>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" enableGPUValidationMode="1" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="TrentoMove.app" BlueprintName="TrentoMove" ReferencedContainer="container:TrentoMove.xcodeproj"/></BuildableProductRunnable></LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"/>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
# Keep a separate diagnostic scheme so GPU validation can still be reproduced.
normal_scheme = (scheme_dir / 'TrentoMove.xcscheme').read_text()
(scheme_dir / 'TrentoMove-MetalDiagnostics.xcscheme').write_text(normal_scheme.replace(' enableGPUValidationMode="1"', ''))
print('Generated',project)

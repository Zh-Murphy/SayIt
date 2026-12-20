"""Generate the two-target Xcode project without adding build-time dependencies."""
from pathlib import Path
import hashlib,plistlib,os,shutil
os.chdir(Path(__file__).resolve().parent)
objects={}
def obj(key,isa,**values):
    ref=hashlib.sha1(key.encode()).hexdigest()[:24].upper()
    assert ref not in objects,key
    objects[ref]=dict(isa=isa,**values)
    return ref
def plist(path,data):
    Path(path).write_bytes(plistlib.dumps(data))
def configs(name,values):
    ids=[]
    for mode in ['Debug','Release']:
        settings=dict(values)
        settings.update(SWIFT_OPTIMIZATION_LEVEL='-Onone' if mode=='Debug' else '-O')
        ids.append(obj(name+mode,'XCBuildConfiguration',name=mode,buildSettings=settings))
    return obj(name+'configs','XCConfigurationList',buildConfigurations=ids,defaultConfigurationName='Release',defaultConfigurationIsVisible='0')
rootconfigs=configs('Root',dict(SDKROOT='iphoneos',IPHONEOS_DEPLOYMENT_TARGET='17.0',SWIFT_VERSION='5.0',CLANG_ENABLE_MODULES='YES',
    TARGETED_DEVICE_FAMILY='1',SUPPORTS_MACCATALYST='NO',SUPPORTED_PLATFORMS='iphoneos',ENABLE_USER_SCRIPT_SANDBOXING='YES',
    DEVELOPMENT_TEAM=os.environ.get('DEVELOPMENT_TEAM',''),CODE_SIGN_STYLE='Automatic',SAYIT_BASE_ID=os.environ.get('SAYIT_BASE_ID','org.example.sayit.voice'),SAYIT_GROUP='group.$(SAYIT_BASE_ID)'))
products=[];targets=[];sources={}
def source(path):
    if path not in sources:
        suffix=Path(path).suffix
        kind={'.xcassets':'folder.assetcatalog','.c':'sourcecode.c.c','.swift':'sourcecode.swift','.h':'sourcecode.c.h','.plist':'text.plist.xml','.entitlements':'text.plist.entitlements','.txt':'text'}.get(suffix,'folder' if path=='Keyboard/Rime' else 'file')
        sources[path]=obj(path,'PBXFileReference',path=path,lastKnownFileType=kind,sourceTree='SOURCE_ROOT')
    return sources[path]
def files(name,paths):
    return [obj(name+path,'PBXBuildFile',fileRef=source(path)) for path in paths]
for ext in [True,False]:
    name='SayItKeyboard' if ext else 'SayIt'
    folder='Keyboard' if ext else 'App'
    ent=folder+'/SayIt.entitlements'
    info=folder+'/Info.plist'
    source(info);source(ent)
    product=obj('output'+name,'PBXFileReference',explicitFileType='wrapper.app-extension' if ext else 'wrapper.application',
        path=name+('.appex' if ext else '.app'),sourceTree='BUILT_PRODUCTS_DIR',includeInIndex='0')
    products.append(product)
    config=dict(PRODUCT_NAME=name,PRODUCT_BUNDLE_IDENTIFIER='$(SAYIT_BASE_ID)'+('.keyboard' if ext else ''),
        CODE_SIGN_ENTITLEMENTS=ent,INFOPLIST_FILE=info,GENERATE_INFOPLIST_FILE='NO',CURRENT_PROJECT_VERSION='7',
        MARKETING_VERSION='1.4.2',LD_RUNPATH_SEARCH_PATHS=['$(inherited)','@executable_path/Frameworks','@executable_path/../../Frameworks'])
    properties=dict(CFBundleExecutable='$(EXECUTABLE_NAME)',CFBundleIdentifier='$(PRODUCT_BUNDLE_IDENTIFIER)',CFBundleName="声笺",
        CFBundleDisplayName='声笺',CFBundleShortVersionString='$(MARKETING_VERSION)',CFBundleVersion='$(CURRENT_PROJECT_VERSION)',
        CFBundleInfoDictionaryVersion='6.0',CFBundlePackageType='XPC!' if ext else 'APPL',CFBundleDevelopmentRegion='zh-Hans',
        SayItGroup='$(SAYIT_GROUP)')
    paths=['Shared/Library.swift','Shared/Handoff.swift','Shared/Ice.swift','Shared/Link.swift','Shared/Direct.swift']+[str(p) for p in sorted(Path(folder).glob('*.swift'))]
    if ext:
        config.update(APPLICATION_EXTENSION_API_ONLY='YES',SKIP_INSTALL='YES')
        properties['NSExtension']=dict(NSExtensionPointIdentifier='com.apple.keyboard-service',NSExtensionPrincipalClass='$(PRODUCT_MODULE_NAME).Keyboard',
            NSExtensionAttributes=dict(IsASCIICapable=True,PrefersRightToLeft=False,PrimaryLanguage='zh-Hans',RequestsOpenAccess=True))
        properties.update(NSMicrophoneUsageDescription='点下听写时采音，仅交给你的配对 Mac 转写。',NSLocalNetworkUsageDescription='仅连接已配对的 Mac 进行听写。',NSBonjourServices=['_sayitvoice._tcp'])
        source('Keyboard/RimeHost.h')
        paths.append('Keyboard/RimeHost.c')
        lib='$(SRCROOT)/Build/rime/librime-static.xcframework/ios-arm64'
        config.update(SWIFT_OBJC_BRIDGING_HEADER='Keyboard/RimeHost.h',HEADER_SEARCH_PATHS=[lib+'/Headers'],
            OTHER_LDFLAGS=['$(inherited)','-force_load',lib+'/librime.a','-lc++','-lz','-liconv'])
        resources=['Keyboard/Rime','Keyboard/Ice-LICENSE.txt','Keyboard/Rime-LICENSE.txt','Keyboard/Rime-Notices.txt']
    else:
        properties['CFBundleURLTypes']=[dict(CFBundleURLName='org.example.sayit.voice.prepare',CFBundleURLSchemes=['shengjian-voice'])]
        source('App/ASR.h')
        config.update(ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon',SWIFT_OBJC_BRIDGING_HEADER='App/ASR.h',HEADER_SEARCH_PATHS=['$(SRCROOT)/../client/src-tauri/vendor/transcribe-cpp-sys/include'],
            LIBRARY_SEARCH_PATHS=['$(SRCROOT)/Build/iphoneos'],OTHER_LDFLAGS=['$(inherited)','-lSayItASR','-lc++','-framework','Accelerate'])
        properties.update(UIFileSharingEnabled=True,LSSupportsOpeningDocumentsInPlace=True,UILaunchScreen={},UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait'],
            UIBackgroundModes=['audio'],NSMicrophoneUsageDescription='听写时录制你的语音。键盘待命时不保存声音。',
            NSLocalNetworkUsageDescription='仅与已配对的 Mac 同步听写文字和词库，并可由 Mac 识别当前语音。',
            NSCameraUsageDescription='相机只用于扫描 Mac 显示的配对二维码。',NSBonjourServices=['_sayitvoice._tcp'],
            ITSAppUsesNonExemptEncryption=False)
        resources=['../client/src-tauri/resources/SenseVoiceSmall-Q8_0.gguf','App/Assets.xcassets','../LICENSE','../client/src-tauri/vendor/transcribe-cpp-sys/LICENSE']
        resources=resources[:-1]+['App/Transcribe-LICENSE.txt']
        nano=Path("Build/Fun-ASR-Nano-2512-Q8_0.gguf")
        source_model=Path(os.environ.get("SHENGJIAN_NANO", Path.home()/"Library/Application Support/local.sayit.intel.offline/models/funasr-nano-2512-gguf"/nano.name)).expanduser()
        if not nano.is_file() and source_model.is_file():
            nano.parent.mkdir(exist_ok=True)
            shutil.copyfile(source_model,nano)
        if nano.is_file():
            with nano.open("rb") as f:
                assert hashlib.file_digest(f,'sha256').hexdigest()=='681caef6df15a2c0e153b40ca7fe4087fdf65751fa5e6fe605d8a75dff969e61'
            resources.append(str(nano))
        Path('App/Transcribe-LICENSE.txt').write_bytes(Path('../client/src-tauri/vendor/transcribe-cpp-sys/LICENSE').read_bytes())
    plist(ent,{'com.apple.security.application-groups':['$(SAYIT_GROUP)']})
    plist(info,properties)
    phases=[]
    for key,kind,paths_ in [('sources','Sources',paths),('resources','Resources',resources),('frameworks','Frameworks',[])]:
        phases.append(obj(name+key,'PBX'+kind+'BuildPhase',files=files(name,paths_),buildActionMask='2147483647',runOnlyForDeploymentPostprocessing='0'))
    deps=[]
    if not ext:
        copy=obj('embed','PBXBuildFile',fileRef=products[0],settings=dict(ATTRIBUTES=['RemoveHeadersOnCopy']))
        phases.append(obj('embedphase','PBXCopyFilesBuildPhase',files=[copy],name='Embed Keyboard',dstPath='',dstSubfolderSpec='13',buildActionMask='2147483647',runOnlyForDeploymentPostprocessing='0'))
        deps.append(obj('dep','PBXTargetDependency',target=targets[0]))
    target=obj(name,'PBXNativeTarget',name=name,productName=name,productReference=product,buildPhases=phases,buildRules=[],
        dependencies=deps,buildConfigurationList=configs(name,config),productType='com.apple.product-type.'+('app-extension' if ext else 'application'))
    targets.append(target)
prod=obj('products','PBXGroup',name='Products',children=products,sourceTree='<group>')
main=obj('root','PBXGroup',children=list(sources.values())+[prod],sourceTree='<group>')
root=obj('project','PBXProject',mainGroup=main,productRefGroup=prod,developmentRegion='zh-Hans',knownRegions=['zh-Hans','en','Base'],
    projectDirPath='',projectRoot='',compatibilityVersion='Xcode 14.0',buildConfigurationList=rootconfigs,targets=targets[::-1],
    attributes=dict(BuildIndependentTargetsInParallel='YES',LastUpgradeCheck='2660'))
Path('SayIt.xcodeproj').mkdir(exist_ok=True)
plist('SayIt.xcodeproj/project.pbxproj',dict(archiveVersion='1',classes={},objectVersion='56',objects=objects,rootObject=root))

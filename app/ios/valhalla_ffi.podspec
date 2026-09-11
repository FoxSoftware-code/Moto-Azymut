# Silnik offline dla iOS. Wpinany WARUNKOWO (patrz Podfile): xcframework
# powstaje z app/native/build_ios.sh i nie lezy w repo, wiec bez niego
# aplikacja buduje sie jak wczesniej, tylko bez routingu bez zasiegu.
Pod::Spec.new do |s|
  s.name             = 'valhalla_ffi'
  s.version          = '0.1.0'
  s.summary          = 'Silnik routingu Valhalla dla trybu offline.'
  s.description      = 'Cztery symbole C nad valhalla::tyr::actor_t, wolane przez dart:ffi.'
  s.homepage         = 'https://github.com/FoxSoftware-code/Moto-Azymut'
  s.license          = { :type => 'GPL-3.0', :file => '../../LICENSE' }
  s.author           = { 'Moto Azymut' => 'https://github.com/FoxSoftware-code/Moto-Azymut' }
  s.source           = { :path => '.' }
  s.platform         = :ios, '16.4'
  s.vendored_frameworks = 'valhalla_ffi.xcframework'

  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }

  # Bez tego wszystko sie kompiluje, a "symbol not found" wychodzi dopiero
  # na telefonie: przy linkowaniu statycznym Dart siega po DynamicLibrary.process(),
  # a linker Apple wycina symbole, ktorych nikt nie wola z kodu natywnego.
  #
  # Flagi musza stac w user_target_xcconfig, a nie w pod_target_xcconfig:
  # archiwum wchodzi do binarki Runnera (to jego linkowanie widzi -l"..."),
  # a pod_target_xcconfig do Runnera nie dociera. Postawione w zlym miejscu
  # daja binarke, ktora linkuje sie bez slowa skargi i nie ma w srodku ani
  # jednego symbolu Valhalli - sprawdzalne przez `nm Runner.app/Runner`.
  #
  # -lc++ i -lz dokladamy z tego samego powodu: binarka Runnera jest
  # ObjC/Swift, wiec Xcode nie linkuje jej z biblioteka standardowa C++ ani
  # z zlib - a Valhalla i protobuf potrzebuja obu.
  s.user_target_xcconfig = {
    'OTHER_LDFLAGS' => '-Wl,-u,_valhalla_ffi_create -Wl,-u,_valhalla_ffi_route ' \
                       '-Wl,-u,_valhalla_ffi_free -Wl,-u,_valhalla_ffi_destroy ' \
                       '-lc++ -lz',
  }
end

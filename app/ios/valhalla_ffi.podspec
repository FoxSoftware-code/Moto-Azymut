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
  s.platform         = :ios, '13.0'
  s.vendored_frameworks = 'valhalla_ffi.xcframework'

  # Bez tego wszystko sie kompiluje, a "symbol not found" wychodzi dopiero
  # na telefonie: przy linkowaniu statycznym Dart siega po DynamicLibrary.process(),
  # a linker Apple wycina symbole, ktorych nikt nie wola z kodu natywnego.
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'OTHER_LDFLAGS' => '-Wl,-u,_valhalla_ffi_create -Wl,-u,_valhalla_ffi_route ' \
                       '-Wl,-u,_valhalla_ffi_free -Wl,-u,_valhalla_ffi_destroy',
  }
end

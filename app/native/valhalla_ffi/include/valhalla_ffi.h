/*
 * Cztery symbole C nad valhalla::tyr::actor_t.
 *
 * Waski kontrakt jest waski, bo Valhalla taka jest: actor_t bierze JSON
 * i oddaje JSON - dokladnie ten sam schemat, co jej API HTTP. Dzieki temu
 * jeden builder zapytan i jeden parser po stronie Darta obsluguja i silnik
 * na telefonie, i instancje.
 *
 * WLASNOSC PAMIECI. To jedyne miejsce, w ktorym da sie ja zlamac po cichu:
 *
 *  - const char* na wejsciu nalezy do wolajacego. Implementacja kopiuje je
 *    do std::string i nie trzyma wskaznika po powrocie.
 *  - char* na wyjsciu (valhalla_ffi_route, *error) alokuje malloc po stronie
 *    C++, a wlasnosc przechodzi na wolajacego. Zwalnia WYLACZNIE
 *    valhalla_ffi_free - nigdy free()/malloc.free z Darta, bo alokator ma
 *    byc jeden.
 *  - uchwyt powstaje i ginie w TYM SAMYM WATKU. actor_t nie jest bezpieczny
 *    watkowo, dlatego po stronie Darta siedzi w izolacie roboczej i nigdy
 *    jej nie opuszcza. Po valhalla_ffi_destroy zadne wywolanie nie jest legalne.
 *
 * Zaden wyjatek C++ nie przekracza tej granicy: wyjatek przechodzacy przez
 * ramke FFI to natychmiastowy SIGABRT w procesie aplikacji, czyli utrata
 * calej trasy zamiast jednego komunikatu.
 */
#ifndef VALHALLA_FFI_H_
#define VALHALLA_FFI_H_

#ifdef __cplusplus
extern "C" {
#endif

#define VALHALLA_FFI_EXPORT __attribute__((visibility("default")))

typedef struct valhalla_ffi_actor valhalla_ffi_actor;

/*
 * Tworzy aktora z trescia valhalla.json (UTF-8, zakonczona NUL).
 *
 * Zwraca NULL, gdy silnik nie wstal - wtedy *error dostaje komunikat do
 * zwolnienia przez valhalla_ffi_free. Po stronie Darta to jest
 * ValhallaUnavailable, czyli "brak narzedzia", a nie "brak trasy".
 * Gdy error == NULL, komunikat przepada, ale nic sie nie wycieka.
 */
VALHALLA_FFI_EXPORT valhalla_ffi_actor* valhalla_ffi_create(const char* config_json,
                                                            char** error);

/*
 * Liczy trase. Wejscie i wyjscie w formacie /route Valhalli.
 *
 * Blad silnika wraca ODPOWIEDZIA z polem error_code, a nie NULL-em - wtedy
 * po stronie Darta jest jedna sciezka parsowania. NULL zostaje wylacznie na
 * awarie katastrofalna (uchwyt == NULL, brak pamieci na sama odpowiedz).
 */
VALHALLA_FFI_EXPORT char* valhalla_ffi_route(valhalla_ffi_actor* actor,
                                             const char* request_json);

/* Zwalnia string oddany przez valhalla_ffi_route albo valhalla_ffi_create. */
VALHALLA_FFI_EXPORT void valhalla_ffi_free(char* ptr);

/* Niszczy aktora. NULL jest dozwolony i nic nie robi. */
VALHALLA_FFI_EXPORT void valhalla_ffi_destroy(valhalla_ffi_actor* actor);

#ifdef __cplusplus
}
#endif

#endif /* VALHALLA_FFI_H_ */

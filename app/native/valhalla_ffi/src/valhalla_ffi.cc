#include "valhalla_ffi.h"

#include <boost/property_tree/json_parser.hpp>
#include <boost/property_tree/ptree.hpp>
#include <valhalla/exceptions.h>
#include <valhalla/tyr/actor.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <string>

namespace {

// Kopia stringa na stercie C. malloc, nie new[], bo zwalnia ja valhalla_ffi_free,
// a ten ma byc jedna droga wyjscia dla wszystkiego, co oddajemy Dartowi.
char* dup(const std::string& text) {
  char* out = static_cast<char*>(std::malloc(text.size() + 1));
  if (out == nullptr) {
    return nullptr;
  }
  std::memcpy(out, text.c_str(), text.size() + 1);
  return out;
}

// Minimalne cytowanie JSON-a. Komunikat bledu Valhalli potrafi zawierac
// cudzyslow (nazwa costingu, fragment zapytania) - bez tego odpowiedz
// przestalaby sie parsowac akurat w chwili, gdy niesie jedyna informacje
// o tym, co poszlo nie tak.
std::string quote(const std::string& text) {
  std::string out;
  out.reserve(text.size() + 2);
  for (const char c : text) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (static_cast<unsigned char>(c) < 0x20) {
          char escape[7];
          std::snprintf(escape, sizeof(escape), "\\u%04x", c);
          out += escape;
        } else {
          out += c;
        }
    }
  }
  return out;
}

// Ksztalt, ktory czyta valhallaError() w rdzeniu: error_code + error.
std::string error_json(unsigned code, const std::string& message) {
  return "{\"error_code\":" + std::to_string(code) + ",\"error\":\"" + quote(message) + "\"}";
}

// Kod spoza tabeli Valhalli (Loki 1xx, Odin 2xx, Thor 4xx). Rdzen wpuszcza
// nieznany numer w RoutingErrorKind.unknown z oryginalna trescia, zamiast
// go zgadywac - i o to tu chodzi.
constexpr unsigned kInternalErrorCode = 599;

}  // namespace

struct valhalla_ffi_actor {
  explicit valhalla_ffi_actor(const boost::property_tree::ptree& config)
      : actor(config, /*auto_cleanup=*/false) {}

  valhalla::tyr::actor_t actor;
};

extern "C" {

valhalla_ffi_actor* valhalla_ffi_create(const char* config_json, char** error) {
  if (error != nullptr) {
    *error = nullptr;
  }
  try {
    if (config_json == nullptr) {
      throw std::runtime_error("pusta konfiguracja");
    }
    boost::property_tree::ptree config;
    std::istringstream stream(config_json);
    boost::property_tree::read_json(stream, config);
    return new valhalla_ffi_actor(config);
  } catch (const std::exception& e) {
    if (error != nullptr) {
      *error = dup(e.what());
    }
    return nullptr;
  } catch (...) {
    if (error != nullptr) {
      *error = dup("nieznany blad przy tworzeniu aktora");
    }
    return nullptr;
  }
}

char* valhalla_ffi_route(valhalla_ffi_actor* actor, const char* request_json) {
  if (actor == nullptr || request_json == nullptr) {
    return nullptr;
  }
  try {
    return dup(actor->actor.route(std::string(request_json)));
  } catch (const valhalla::valhalla_exception_t& e) {
    // Numer z tabeli Valhalli: "punkt bez drogi w poblizu" i "punkt poza
    // kaflami" to rozne zdania w UI, wiec kod musi przezyc granice FFI.
    return dup(error_json(e.code, e.message));
  } catch (const std::exception& e) {
    return dup(error_json(kInternalErrorCode, e.what()));
  } catch (...) {
    return dup(error_json(kInternalErrorCode, "nieznany blad silnika"));
  }
}

void valhalla_ffi_free(char* ptr) {
  std::free(ptr);
}

void valhalla_ffi_destroy(valhalla_ffi_actor* actor) {
  delete actor;
}

}  // extern "C"

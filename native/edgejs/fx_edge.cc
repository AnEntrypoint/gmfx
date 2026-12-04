#include <unistd.h>

#include <ctime>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "edge_cli.h"
#include "edge_environment.h"
#include "edge_environment_runtime.h"
#include "edge_napi_embedder_hooks.h"
#include "edge_runtime.h"
#include "node_api.h"
#include "unofficial_napi.h"

extern "C" char** uv_setup_args(int argc, char** argv);
static std::string Utf8(napi_env env, napi_value value) {
  size_t length = 0;
  if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) return {};
  std::string text(length, '\0');
  napi_get_value_string_utf8(env, value, text.data(), length + 1, &length);
  return text;
}

static std::string WritePrelude(const char* prelude) {
  char path[] = "/tmp/fx-edge-prelude-XXXXXX";
  const int fd = mkstemp(path);
  if (fd < 0) return {};
  const size_t length = std::strlen(prelude);
  const bool written = write(fd, prelude, length) == static_cast<ssize_t>(length);
  close(fd);
  if (!written) {
    unlink(path);
    return {};
  }
  return path;
}

constexpr unsigned long long kNoDeadlineMs = ~0ULL;

struct FxRunHost {
  const char* bootstrap;
  const char* verbs;
  const char* root;
  const char* source;
  const char* source_name;
  int is_module;
  unsigned long long budget_ms;
  int deny_node_io;
  unsigned long long started_ms;
  void* context;
  char* (*call)(void*, const char*, const char*, unsigned long long);
  void (*sink)(void*, const char*, size_t);
  const char* (*embedded)(void*, const char*, size_t*);
  char* value;
  char* error;
  int exit_code;
  int main_entry;
};

static thread_local FxRunHost* run_host = nullptr;

static unsigned long long NowMs() {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return static_cast<unsigned long long>(ts.tv_sec) * 1000ull + static_cast<unsigned long long>(ts.tv_nsec) / 1000000ull;
}

static char* CopyText(const std::string& text) {
  char* out = static_cast<char*>(std::malloc(text.size() + 1));
  if (out != nullptr) std::memcpy(out, text.c_str(), text.size() + 1);
  return out;
}

static napi_value RunHostCall(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value argv[2];
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) != napi_ok || argc < 2 || run_host == nullptr) {
    napi_throw_type_error(env, nullptr, "fxHost.call needs a verb name and its JSON arguments");
    return nullptr;
  }
  const std::string name = Utf8(env, argv[0]);
  const std::string args = Utf8(env, argv[1]);
  const unsigned long long elapsed = NowMs() - run_host->started_ms;
  const unsigned long long remaining = run_host->budget_ms == kNoDeadlineMs ? kNoDeadlineMs : run_host->budget_ms > elapsed ? run_host->budget_ms - elapsed : 0;
  char* reply = run_host->call(run_host->context, name.c_str(), args.c_str(), remaining);
  napi_value out = nullptr;
  napi_create_string_utf8(env, reply != nullptr ? reply : "", NAPI_AUTO_LENGTH, &out);
  std::free(reply);
  return out;
}

static napi_value RunHostSink(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1];
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) != napi_ok || argc < 1 || run_host == nullptr) return nullptr;
  const std::string text = Utf8(env, argv[0]);
  run_host->sink(run_host->context, text.c_str(), text.size());
  return nullptr;
}

static napi_value RunHostEmbedded(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1];
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) != napi_ok || argc < 1 || run_host == nullptr) return nullptr;
  const std::string name = Utf8(env, argv[0]);
  size_t length = 0;
  const char* text = run_host->embedded(run_host->context, name.c_str(), &length);
  if (text == nullptr) return nullptr;
  napi_value out = nullptr;
  napi_create_string_utf8(env, text, length, &out);
  return out;
}

static napi_value RunHostFinish(napi_env env, napi_callback_info info) {
  size_t argc = 3;
  napi_value argv[3];
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) != napi_ok || argc < 3 || run_host == nullptr) return nullptr;
  napi_valuetype kind;
  if (napi_typeof(env, argv[0], &kind) == napi_ok && kind == napi_string) run_host->value = CopyText(Utf8(env, argv[0]));
  if (napi_typeof(env, argv[1], &kind) == napi_ok && kind == napi_string) run_host->error = CopyText(Utf8(env, argv[1]));
  int32_t code = -1;
  napi_get_value_int32(env, argv[2], &code);
  run_host->exit_code = code;
  return nullptr;
}

static void SetText(napi_env env, napi_value object, const char* key, const char* text) {
  napi_value value = nullptr;
  napi_create_string_utf8(env, text != nullptr ? text : "", NAPI_AUTO_LENGTH, &value);
  napi_set_named_property(env, object, key, value);
}

static void SetFunction(napi_env env, napi_value object, const char* key, napi_callback callback) {
  napi_value function = nullptr;
  napi_create_function(env, key, NAPI_AUTO_LENGTH, callback, nullptr, &function);
  napi_set_named_property(env, object, key, function);
}

static bool InstallRunHost(napi_env env, const FxRunHost& host) {
  napi_value global = nullptr;
  napi_value object = nullptr;
  if (napi_get_global(env, &global) != napi_ok || napi_create_object(env, &object) != napi_ok) return false;
  SetFunction(env, object, "call", RunHostCall);
  SetFunction(env, object, "sink", RunHostSink);
  SetFunction(env, object, "embedded", RunHostEmbedded);
  SetFunction(env, object, "finish", RunHostFinish);
  SetText(env, object, "bootstrap", host.bootstrap);
  SetText(env, object, "verbs", host.verbs);
  SetText(env, object, "root", host.root);
  SetText(env, object, "source", host.source);
  SetText(env, object, "sourceName", host.source_name);
  napi_value flag = nullptr;
  napi_get_boolean(env, host.is_module != 0, &flag);
  napi_set_named_property(env, object, "isModule", flag);
  napi_value budget = nullptr;
  napi_create_double(env, static_cast<double>(host.budget_ms), &budget);
  napi_set_named_property(env, object, "budgetMs", budget);
  napi_value deny = nullptr;
  napi_get_boolean(env, host.deny_node_io != 0, &deny);
  napi_set_named_property(env, object, "denyNodeIo", deny);
  napi_value main_entry = nullptr;
  napi_get_boolean(env, host.main_entry != 0, &main_entry);
  napi_set_named_property(env, object, "mainEntry", main_entry);
  return napi_set_named_property(env, global, "fxHost", object) == napi_ok;
}

extern "C" int fx_runcode_execute_edge(const char* prelude, const char* bootstrap, size_t bootstrap_length,
                                       const char* verbs_json, const char* root, const char* source,
                                       size_t source_length, const char* source_name, int is_module,
                                       unsigned long long budget_ms, int deny_node_io, void* context,
                                       char* (*call)(void*, const char*, const char*, unsigned long long),
                                       void (*sink)(void*, const char*, size_t),
                                       const char* (*embedded)(void*, const char*, size_t*),
                                       char** out_value, char** out_error, int* out_exit_code) {
  *out_value = nullptr;
  *out_error = nullptr;
  *out_exit_code = -1;
  const std::string bootstrap_text(bootstrap, bootstrap_length);
  const std::string source_text(source, source_length);
  FxRunHost host{bootstrap_text.c_str(), verbs_json, root, source_text.c_str(), source_name, is_module, budget_ms, deny_node_io, NowMs(), context, call, sink, embedded, nullptr, nullptr, -1, 0};
  run_host = &host;
  char name[] = "fx";
  char* argv[] = {name, nullptr};
  uv_setup_args(1, argv);
  EdgeInitializeCliProcess();
  std::string error;
  unofficial_napi_env_create_options create_options{};
  EdgeInitializeNapiEnvCreateOptions(&create_options);
  unofficial_napi_runtime_options runtime_options{};
  runtime_options.size = sizeof(runtime_options);
  runtime_options.version = UNOFFICIAL_NAPI_RUNTIME_OPTIONS_VERSION;
  napi_env env = nullptr;
  unofficial_napi_env_owner owner = nullptr;
  const std::vector<std::string> exec_argv;
  int status = 1;
  if (EdgeInitializeOpenSslForExecArgv(exec_argv, false, &error) &&
      unofficial_napi_configure_runtime(&runtime_options) == napi_ok &&
      unofficial_napi_create_env(8, &create_options, &env, &owner) == napi_ok &&
      EdgeAttachEnvironmentForRuntime(env) && InstallRunHost(env, host)) {
    const std::string prelude_path = WritePrelude(prelude);
    char main_path[] = "/tmp/fx-edge-main-XXXXXX";
    const int main_fd = mkstemp(main_path);
    if (prelude_path.empty() || main_fd < 0) {
      error = "fx could not stage the edge run files";
    } else {
      close(main_fd);
      EdgeSetExecArgv({"--require", prelude_path});
      EdgeSetCurrentScriptPath(main_path);
      EdgeRunScriptFileWithLoop(env, main_path, &error, true);
      unlink(main_path);
    }
    if (!prelude_path.empty()) unlink(prelude_path.c_str());
    EdgeEnvironmentRunCleanup(env);
    EdgeEnvironmentRunAtExitCallbacks(env);
    EdgeEnvironmentDetach(env);
  } else if (error.empty()) {
    error = "fx could not start the edgejs runtime";
  }
  if (owner != nullptr) unofficial_napi_release_env(owner, nullptr);
  run_host = nullptr;
  *out_value = host.value;
  *out_error = host.error;
  *out_exit_code = host.exit_code;
  if (host.value == nullptr && host.error == nullptr && host.exit_code < 0) {
    *out_error = CopyText(error.empty() ? "the body stopped before it returned" : error);
  }
  status = host.error != nullptr ? 1 : 0;
  return status;
}

extern "C" int fx_edge_run_entry(const char* prelude, const char* bootstrap, size_t bootstrap_length, const char* verbs_json, const char* root, const char* entry,
                                    int script_argc, const char* const* script_argv, void* context,
                                    char* (*call)(void*, const char*, const char*, unsigned long long),
                                    void (*sink)(void*, const char*, size_t),
                                    const char* (*embedded)(void*, const char*, size_t*)) {
  const std::string bootstrap_text(bootstrap, bootstrap_length);
  FxRunHost host{bootstrap_text.c_str(), verbs_json, root, "", entry, 0, kNoDeadlineMs, 0, NowMs(), context, call, sink, embedded, nullptr, nullptr, -1, 1};
  run_host = &host;
  char name[] = "fx";
  char* argv[] = {name, nullptr};
  uv_setup_args(1, argv);
  EdgeInitializeCliProcess();
  std::string error;
  unofficial_napi_env_create_options create_options{};
  EdgeInitializeNapiEnvCreateOptions(&create_options);
  unofficial_napi_runtime_options runtime_options{};
  runtime_options.size = sizeof(runtime_options);
  runtime_options.version = UNOFFICIAL_NAPI_RUNTIME_OPTIONS_VERSION;
  napi_env env = nullptr;
  unofficial_napi_env_owner owner = nullptr;
  const std::vector<std::string> exec_argv;
  std::vector<std::string> script_args;
  for (int index = 0; index < script_argc; index += 1) script_args.emplace_back(script_argv[index]);
  int code = 1;
  if (EdgeInitializeOpenSslForExecArgv(exec_argv, false, &error) &&
      unofficial_napi_configure_runtime(&runtime_options) == napi_ok &&
      unofficial_napi_create_env(8, &create_options, &env, &owner) == napi_ok &&
      EdgeAttachEnvironmentForRuntime(env) && InstallRunHost(env, host)) {
    const std::string prelude_path = WritePrelude(prelude);
    if (prelude_path.empty()) {
      error = "fx could not stage the edge run prelude";
    } else {
      EdgeSetExecArgv({"--require", prelude_path});
      EdgeSetScriptArgv(script_args);
      EdgeSetCurrentScriptPath(entry);
      code = EdgeRunScriptFileWithLoop(env, entry, &error, true);
      unlink(prelude_path.c_str());
    }
    EdgeEnvironmentRunCleanup(env);
    EdgeEnvironmentRunAtExitCallbacks(env);
    EdgeEnvironmentDetach(env);
  } else if (error.empty()) {
    error = "fx could not start the edgejs runtime";
  }
  if (owner != nullptr) unofficial_napi_release_env(owner, nullptr);
  run_host = nullptr;
  if (!error.empty()) std::fprintf(stderr, "%s\n", error.c_str());
  return code;
}

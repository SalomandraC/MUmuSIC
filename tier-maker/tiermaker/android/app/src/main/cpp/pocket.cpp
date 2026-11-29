#include <jni.h>
#include "llama.h"
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

// Calls are serialized by the Android background task queue.
static std::string generate(const char *path, const std::string &command) {
    static const bool initialized = [] { llama_backend_init(); return true; }();
    static std::unique_ptr<llama_model, decltype(&llama_model_free)> model(nullptr, llama_model_free);
    if (!model) model.reset(llama_model_load_from_file(path, llama_model_default_params()));
    if (!model) throw std::runtime_error("Cannot load Pocket weights");
    auto params = llama_context_default_params();
    params.n_ctx = 512;
    params.n_batch = 512;
    params.n_threads = 4;
    params.n_threads_batch = 4;
    std::unique_ptr<llama_context, decltype(&llama_free)> ctx(llama_init_from_model(model.get(), params), llama_free);
    if (!ctx) throw std::runtime_error("Cannot initialize Pocket context");
    const auto *vocab = llama_model_get_vocab(model.get());
    std::string prompt = "<|im_start|>system\nExtract the requested song title from a play command. Convert spoken numbers to digits. For example: play me track four hundred four -> {\"title\":\"404\"}. Return an empty title for unrelated commands.<|im_end|>\n<|im_start|>user\n" + command + "<|im_end|>\n<|im_start|>assistant\n";
    std::vector<llama_token> tokens(416);
    int count = llama_tokenize(vocab, prompt.data(), prompt.size(), tokens.data(), tokens.size(), false, true);
    if (count <= 0) throw std::runtime_error("Voice command too long");
    auto batch = llama_batch_get_one(tokens.data(), count);
    std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> sampler(llama_sampler_chain_init(llama_sampler_chain_default_params()), llama_sampler_free);
    const char *grammar = R"GRAM(root ::= "{" ws "\"title\"" ws ":" ws "\"" [^"\\\x00-\x1F]* "\"" ws "}"
ws ::= [ \t]*
)GRAM";
    auto constraint = llama_sampler_init_grammar(vocab, grammar, "root");
    if (!constraint) throw std::runtime_error("Invalid output grammar");
    llama_sampler_chain_add(sampler.get(), constraint);
    llama_sampler_chain_add(sampler.get(), llama_sampler_init_greedy());
    std::string result;
    llama_token token;
    // Название в JSON короткое — длинный «мусор» обрываем быстрее.
    for (int i = 0; i < 48; ++i) {
        if (llama_decode(ctx.get(), batch) != 0) throw std::runtime_error("Pocket inference failed");
        token = llama_sampler_sample(sampler.get(), ctx.get(), -1);
        if (llama_vocab_is_eog(vocab, token)) return result;
        char piece[512];
        int n = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, false);
        if (n < 0) throw std::runtime_error("Invalid token");
        result.append(piece, n);
        batch = llama_batch_get_one(&token, 1);
    }
    throw std::runtime_error("Incomplete model response");
}

extern "C" JNIEXPORT jbyteArray JNICALL Java_com_example_mumusic_Pocket_generate(JNIEnv *env, jobject, jstring file, jbyteArray text) {
    const char *path = env->GetStringUTFChars(file, nullptr);
    if (!path) return nullptr;
    std::string localPath(path);
    env->ReleaseStringUTFChars(file, path);
    try {
        std::string command(env->GetArrayLength(text), '\0');
        env->GetByteArrayRegion(text, 0, command.size(), reinterpret_cast<jbyte *>(command.data()));
        auto output = generate(localPath.c_str(), command);
        auto bytes = env->NewByteArray(output.size());
        if (bytes) env->SetByteArrayRegion(bytes, 0, output.size(), reinterpret_cast<const jbyte *>(output.data()));
        return bytes;
    } catch (const std::exception &error) {
        env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), error.what());
        return nullptr;
    }
}

#include <jni.h>
#include "llama.h"
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

static std::string generate(const char *path, const std::string &command, bool mood) {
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
    std::string prompt;
    std::string choices;
    if (!mood) {
        if (command.size() < 3 || command[0] < '1' || command[0] > '5' || command[1] != '\n')
            throw std::runtime_error("Invalid candidate count");
        choices = std::string("root ::= [0-") + command[0] + "]\n";
        prompt = "<|im_start|>system\nMatch the query to a song. Return the best matching option number.<|im_end|>\n<|im_start|>user\n" + command.substr(2) + "\n0. No match<|im_end|>\n<|im_start|>assistant\nBest match: ";
    }
    if (mood) {
        prompt = "<|im_start|>system\nClassify the requested music, not the speaker's feelings. "
                 "Return valence (happy/sad/any), energy (low/medium/high/any), voice (instrumental/any), separated by commas. "
                 "Examples: workout -> any,high,any; for sleep -> any,low,any; "
                 "весёлое, но не слишком интенсивное -> happy,medium,any; грустное без слов -> sad,any,instrumental."
                 "<|im_end|>\n<|im_start|>user\n" + command + "<|im_end|>\n<|im_start|>assistant\n";
    }
    std::vector<llama_token> tokens(416);
    int count = llama_tokenize(vocab, prompt.data(), prompt.size(), tokens.data(), tokens.size(), false, true);
    if (count <= 0) throw std::runtime_error("Voice command too long");
    auto batch = llama_batch_get_one(tokens.data(), count);
    std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> sampler(llama_sampler_chain_init(llama_sampler_chain_default_params()), llama_sampler_free);
    const char *grammar = choices.c_str();
    if (mood) grammar = R"GRAM(root ::= ("happy" | "sad" | "any") "," ("low" | "medium" | "high" | "any") "," ("instrumental" | "any")
)GRAM";
    auto constraint = llama_sampler_init_grammar(vocab, grammar, "root");
    if (!constraint) throw std::runtime_error("Invalid output grammar");
    llama_sampler_chain_add(sampler.get(), constraint);
    llama_sampler_chain_add(sampler.get(), llama_sampler_init_greedy());
    std::string result;
    llama_token token;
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

extern "C" JNIEXPORT jbyteArray JNICALL Java_com_example_mumusic_Pocket_generate(JNIEnv *env, jobject, jstring file, jbyteArray text, jboolean mood) {
    const char *path = env->GetStringUTFChars(file, nullptr);
    if (!path) return nullptr;
    std::string localPath(path);
    env->ReleaseStringUTFChars(file, path);
    try {
        std::string command(env->GetArrayLength(text), '\0');
        env->GetByteArrayRegion(text, 0, command.size(), reinterpret_cast<jbyte *>(command.data()));
        auto output = generate(localPath.c_str(), command, mood);
        auto bytes = env->NewByteArray(output.size());
        if (bytes) env->SetByteArrayRegion(bytes, 0, output.size(), reinterpret_cast<const jbyte *>(output.data()));
        return bytes;
    } catch (const std::exception &error) {
        env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), error.what());
        return nullptr;
    }
}

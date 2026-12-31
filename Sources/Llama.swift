import Foundation
import llama

/// Model językowy na samym procesorze: karta graficzna jest w iPhonie zablokowana, gdy ekran jest wygaszony.
/// Nie używać z dwóch wątków naraz.
final class Llama {
    private let model: OpaquePointer, ctx: OpaquePointer, vocab: OpaquePointer
    private let none = UnsafeMutablePointer<ggml_backend_dev_t?>.allocate(capacity: 1)

    init?(path: String) {
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
        none.initialize(to: nil)             // pusta lista urządzeń
        var m = llama_model_default_params()
        m.devices = none
        m.n_gpu_layers = 0
        m.load_mode = LLAMA_LOAD_MODE_MMAP   // plik zostaje na dysku, pamięć aplikacji rośnie niewiele
        m.use_extra_bufts = false
        guard let model = llama_model_load_from_file(path, m) else { none.deallocate(); return nil }
        var c = llama_context_default_params()
        c.n_ctx = 1024
        c.n_batch = 512
        c.n_threads = 4
        c.n_threads_batch = 4
        c.offload_kqv = false
        c.op_offload = false
        guard let ctx = llama_init_from_model(model, c), let vocab = llama_model_get_vocab(model) else { llama_model_free(model); none.deallocate(); return nil }
        self.model = model
        self.ctx = ctx
        self.vocab = vocab
    }

    deinit { llama_free(ctx); llama_model_free(model); none.deallocate() }

    /// Kończy na pierwszym pełnym zdaniu, żeby odpowiedź była szybka.
    func answer(_ prompt: String, limit: Int = 60, seconds: Double = 12) -> String? {
        var tokens = tokenize(wrap(prompt))
        guard !tokens.isEmpty, tokens.count < 800 else { return nil }
        llama_memory_clear(llama_get_memory(ctx), true)
        guard let chain = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { return nil }
        defer { llama_sampler_free(chain) }
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(40))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(0.6))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(UInt32.random(in: 0..<UInt32.max)))
        let end = Date().addingTimeInterval(seconds)
        var i = 0
        while i < tokens.count {
            let n = min(256, tokens.count - i), at = i
            let ok = tokens.withUnsafeMutableBufferPointer { llama_decode(ctx, llama_batch_get_one($0.baseAddress! + at, Int32(n))) }
            guard ok == 0, Date() < end else { return nil }
            i += n
        }
        var bytes: [UInt8] = []
        for _ in 0..<limit {
            var t = llama_sampler_sample(chain, ctx, -1)
            if llama_vocab_is_eog(vocab, t) || Date() > end { break }
            bytes += piece(t)
            if bytes.count > 12, let l = bytes.last, l == 46 || l == 33 || l == 63 { break }   // . ! ?
            guard llama_decode(ctx, llama_batch_get_one(&t, 1)) == 0 else { break }
        }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Układ rozmowy z samego pliku modelu, a gdy go nie ma, układ opisany przez autorów Bielika.
    private func wrap(_ prompt: String) -> String {
        if let t = llama_model_chat_template(model, nil) {
            let made: String? = "user".withCString { role in prompt.withCString { text in
                var msg = llama_chat_message(role: role, content: text)
                var buf = [CChar](repeating: 0, count: prompt.utf8.count * 2 + 1024)
                let n = Int(llama_chat_apply_template(t, &msg, 1, true, &buf, Int32(buf.count)))
                return n > 0 && n <= buf.count ? String(decoding: buf[..<n].map { UInt8(bitPattern: $0) }, as: UTF8.self) : nil
            } }
            if let made { return made }
        }
        return "<|start_header_id|>user<|end_header_id|>\n\n\(prompt)<|eot_id|><|start_header_id|>assistant<|end_header_id|>\n\n"
    }

    private func tokenize(_ text: String) -> [llama_token] {
        let size = text.utf8.count
        var out = [llama_token](repeating: 0, count: size + 16)
        let n = llama_tokenize(vocab, text, Int32(size), &out, Int32(out.count), true, true)
        return n > 0 ? Array(out[..<Int(n)]) : []
    }

    private func piece(_ t: llama_token) -> [UInt8] {
        var buf = [CChar](repeating: 0, count: 128)
        let n = llama_token_to_piece(vocab, t, &buf, Int32(buf.count), 0, false)
        return n > 0 ? buf[..<Int(n)].map { UInt8(bitPattern: $0) } : []
    }
}

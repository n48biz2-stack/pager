# Robi malutki model testowy ze słownika Llamy 3 i losowych wag.
import sys, numpy as np, gguf
r = gguf.GGUFReader(sys.argv[1]); w = gguf.GGUFWriter(sys.argv[2], "llama")
for k, f in r.fields.items():
    if k.startswith("GGUF.") or k.startswith("llama.") or k in ("general.architecture",): continue
    v = f.contents(); t = f.types[0]
    w.add_array(k, v) if t == gguf.GGUFValueType.ARRAY else w.add_key_value(k, v, t)
n = len(r.fields["tokenizer.ggml.tokens"].data); d, ff = 64, 128
w.add_context_length(2048); w.add_embedding_length(d); w.add_block_count(1); w.add_feed_forward_length(ff); w.add_head_count(4); w.add_head_count_kv(4); w.add_layer_norm_rms_eps(1e-5); w.add_rope_dimension_count(16); w.add_vocab_size(n)
g = np.random.default_rng(1); R = lambda *s: (g.standard_normal(s) * .05).astype(np.float32)
w.add_tensor("token_embd.weight", R(n, d)); w.add_tensor("output.weight", R(n, d)); w.add_tensor("output_norm.weight", np.ones(d, np.float32))
for x, s in dict(attn_q=(d, d), attn_k=(d, d), attn_v=(d, d), attn_output=(d, d), ffn_gate=(ff, d), ffn_up=(ff, d), ffn_down=(d, ff)).items(): w.add_tensor(f"blk.0.{x}.weight", R(*s))
for x in ("attn_norm", "ffn_norm"): w.add_tensor(f"blk.0.{x}.weight", np.ones(d, np.float32))
w.write_header_to_file(); w.write_kv_data_to_file(); w.write_tensors_to_file(); w.close()

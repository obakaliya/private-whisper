"""Tiny ONNX grammar model, with a guard that rejects rewording."""
import difflib
import re
from pathlib import Path

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

DIR = Path(__file__).parents[2] / "models" / "grammar"
tokenizer = Tokenizer.from_file(str(DIR / "tokenizer.json"))
tokenizer.no_padding()
tokenizer.no_truncation()
tokenizer.no_padding()
tokenizer.no_truncation()
encoder = ort.InferenceSession(str(DIR / "encoder_model_quant.onnx"))
decoder = ort.InferenceSession(str(DIR / "init_decoder_quant.onnx"))

# Words may only be swapped within one of these groups.
SWAPS = [{"a", "an"}, {"is", "are"}, {"was", "were"}, {"has", "have"},
         {"do", "does"}, {"their", "there", "they're"}, {"its", "it's"},
         {"your", "you're"}, {"to", "too"}]
MAY_ADD = {"a", "an", "the", "to"}


def words(text):
    text = text.lower().replace("\u2019", "'")
    return re.findall(r"\d+(?:[.,:]\d+)*|[^\W\d_]+(?:'[^\W\d_]+)*", text)


def same_word(a, b):
    if any(a in group and b in group for group in SWAPS):
        return True
    short, long = sorted((a, b), key=len)
    return short.isalpha() and long in (short + "s", short + "es", short + "ed")


def is_safe(before, after):
    a, b = words(before), words(after)
    for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if op == "equal":
            continue
        if op == "insert" and all(w in MAY_ADD for w in b[j1:j2]):
            continue
        if op == "replace" and i2 - i1 == j2 - j1 and all(map(same_word, a[i1:i2], b[j1:j2])):
            continue
        return False
    return True


def correct(sentence):
    ids = np.array([tokenizer.encode(sentence).ids], dtype=np.int64)
    mask = np.ones_like(ids)
    hidden = encoder.run(None, {"input_ids": ids, "attention_mask": mask})[0]
    out = [0]  # T5 starts with the pad token
    for _ in range(ids.shape[1] + 20):
        logits = decoder.run(None, {
            "input_ids": np.array([out], dtype=np.int64),
            "encoder_attention_mask": mask,
            "encoder_hidden_states": hidden,
        })[0]
        token = int(logits[0, -1].argmax())
        if token == 1:  # end of sentence
            break
        out.append(token)
    return tokenizer.decode(out[1:]).strip()


def proofread(text):
    results = []
    for sentence in re.split(r"(?<=[.?!])\s+", text.strip()):
        fixed = correct(sentence)
        results.append(fixed if fixed and is_safe(sentence, fixed) else sentence)
    return " ".join(results)
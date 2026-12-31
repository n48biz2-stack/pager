# Model głosu może deklarować dodatki, których nie używa, a starsza biblioteka na iPhone'a przez to go odrzuca. Zostawiam tylko używane.
import sys, onnx
m = onnx.load(sys.argv[1])
used = {n.domain for n in m.graph.node} | {""}
keep = [o for o in m.opset_import if o.domain in used]
del m.opset_import[:]
m.opset_import.extend(keep)
onnx.checker.check_model(m, full_check=False) if used == {""} else None
onnx.save(m, sys.argv[1])
print("głos:", [(o.domain, o.version) for o in keep])

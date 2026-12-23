.PHONY: demo test image gate
demo:            ## Re-run the gate on a recorded scan. Needs only python3.
	@mkdir -p out && gunzip -kc docs/data/baseline.xml.gz > out/demo-baseline.xml && gunzip -kc docs/data/hardened.xml.gz > out/demo-hardened.xml
	python3 tools/gate.py check --baseline out/demo-baseline.xml --hardened out/demo-hardened.xml --waivers waivers.json --as-of 2026-12-22
test:
	python3 -m unittest discover -s tests -q
image:           ## Full build. Linux x86_64 with KVM.
	./scripts/build-image.sh
gate:
	python3 tools/gate.py check --baseline out/baseline.xml --hardened out/hardened.xml --waivers waivers.json --summary out/summary.json

# Contributing to Barline

For a bug report, include your operating system, FL Studio version, Barline version, the steps to reproduce and what you expected. For timing issues, include BPM, meter, bar count, sample rate and the measured offset at the first and last bar. A short synthetic test signal is ideal.

Keep private audio, profile information, prompts, signed links, tokens, authentication codes and personal paths out of issues and logs. Report sensitive problems privately through GitHub's security reporting feature if enabled.

## Local checks

From the repository root, use Node.js 22 or later for the offline connector and engine tests.

~~~sh
node Tests/BridgeTest.cjs
node Tests/OAuthTest.cjs
node Tests/PanelTest.cjs
node Tests/ComposerTest.cjs
node Tests/EngineTest.cjs
python3 Tests/controller.py
~~~

On Apple Silicon, run **bash Tests/run.sh** for the full suite. Set **FLTEM** to your stock Empty.flp to include template checks. The template stays on your machine. See [build instructions](GUIDE.md#source-builds) for both platforms. After changing the bridge, rebuild it and include the updated bundle and notices. Run the offline tests against that bundle.

Keep changes focused. Include a short explanation, the checks you ran, and a screenshot for visible changes. Never use a live paid request in an automated test.

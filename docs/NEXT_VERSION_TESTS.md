# Tests for the Next Version

The following tests remain outstanding after Heliora 1.16.0 build 29 and are owed for the next version.

- [ ] **Independent M5 benchmark rerun:** Independently rerun the extended Metal benchmark on a quiet Apple M5 Mac, with no other heavy workloads. Compare High and Classic frame times across all scenes, and record cold-start and in-flight frames separately. The existing M5 results were recorded during development; independent verification did not rerun them because the test Mac was not idle.
- [ ] **Two-Mac co-op test:** Run co-op between an Apple M5 Mac and an Apple M1 Mac in both directions, including the encrypted expedition cue (start, completion, and exit). This test is deferred and still needs to be run.
- [ ] **Third M1 benchmark round:** Run the third Apple M1 round on the Essential tier, which was skipped. In the two completed Essential rounds, every scene's p95 frame time was under 16.7 ms.
- [ ] **Isolated M1 frame investigation:** Investigate isolated Apple M1 frames of up to about 27 ms during Venus atmospheric entry and the seat sweeps. These frames stayed under the 33.3 ms (30 fps) limit; identify their cause and work toward reducing them below 16.7 ms.

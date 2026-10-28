# NASA astronaut evaluation fixtures

These images are test-only material for local/native face-analysis verification. They are not product, demo, marketing, or application-bundle assets. The set provides two caption-identified views of Eileen Collins, a similarly presented different person (Catherine Coleman), and a multi-person STS-63 crew image. Identities below come from NASA captions/metadata, not visual guesses.

## Sources and file records

Downloaded 2026-10-15 from the NASA Image and Video Library's image assets. The listed NASA metadata records identify the people and scenes. “NASA” is the source credit; no third-party credit was shown in the consulted record. This is not an independent copyright clearance or a claim that all NASA-hosted media is public domain.

| Fixture | Evaluation role and caption basis | NASA source record | Direct image asset | Captured | Dimensions | Bytes | SHA-256 |
| --- | --- | --- | --- | --- | ---: | ---: | --- |
| `eileen_collins_s99-00858.jpg` | Eileen Collins positive identity view; NASA metadata calls it her official STS-93 commander portrait. | [S99-00858](https://images.nasa.gov/details/S99-00858) · [metadata JSON](https://images-assets.nasa.gov/image/S99-00858/collection.json) | [NASA large JPEG](https://images-assets.nasa.gov/image/S99-00858/S99-00858~large.jpg) | 1998-10-30 | 1535 × 1920 | 331,888 | `6c18205479f743657ce7fb2d7ea804d2f6188a379123eb0f038904d67f7a4ceb` |
| `eileen_collins_ksc-97pc793.jpg` | Second Collins positive view; NASA's caption identifies Collins while a suit technician assists her with her STS-84 launch/entry suit. The frame includes the technician as well as Collins. | [KSC-97PC793](https://images.nasa.gov/details/KSC-97PC793) · [metadata JSON](https://images-assets.nasa.gov/image/KSC-97PC793/collection.json) | [NASA original JPEG](https://images-assets.nasa.gov/image/KSC-97PC793/KSC-97PC793~orig.jpg) | 1997-05-15 | 2272 × 1794 | 799,166 | `fa33e7a18b019b424a65557ee030f4ea7b9a38e4cc807afcec1383dabc3f0209` |
| `catherine_coleman_s99-03805.jpg` | Different-person comparison; NASA metadata calls this an official alternate portrait of astronaut Catherine G. Coleman. | [S99-03805](https://images.nasa.gov/details/S99-03805) · [metadata JSON](https://images-assets.nasa.gov/image/S99-03805/collection.json) | [NASA large JPEG](https://images-assets.nasa.gov/image/S99-03805/S99-03805~large.jpg) | 1998-11-03 | 1536 × 1920 | 370,952 | `cdb909b071b13ce6033e5462f597ac568c2c26e91d5e41e4332e3f982abc7202` |
| `sts063_crew_9414225.jpg` | Multi-face/group case; NASA identifies the STS-63 crew as Janice E. Voss, Eileen M. Collins, James D. Wetherbee, Vladimir Titov, Bernard A. Harris Jr., and C. Michael Foale. Catherine Coleman was not on this crew. | [9414225](https://images.nasa.gov/details/9414225) · [metadata JSON](https://images-assets.nasa.gov/image/9414225/collection.json) · [NASA STS-63 press kit](https://www.nasa.gov/wp-content/uploads/2023/05/sts-063-press-kit.pdf) | [NASA large JPEG](https://images-assets.nasa.gov/image/9414225/9414225~large.jpg) | 1994-11-15 | 1920 × 1470 | 395,182 | `e1feb73ddf7cec4c76281d51306c7951be40fdbba982aee35427da769e8cd3b2` |

## What the native comparison measures

The native evaluation compares every groupable face descriptor returned for the Collins portrait with every descriptor returned for the second view, then reports the maximum cosine similarity. It does not crop or label a detection as Collins ground truth. Since KSC-97PC793 includes a suit technician, this maximum is a best-pair candidate signal across detected faces, not a verified Collins-to-Collins identity score. The test describes its cutoffs as starting points, not calibrated accuracy or probabilities.

## Use and rights notes

NASA's [Images and Media Usage Guidelines](https://www.nasa.gov/nasa-brand-center/images-and-media/) say NASA material is generally available for factual, educational, or informational use, with NASA acknowledged as the source. They also warn that NASA may host third-party copyrighted material, and NASA's own use does not grant those third-party rights. These four records were selected because their NASA metadata showed NASA as the source and no third-party credit notice; that review is not a legal determination.

Keep these files confined to test/evaluation use and out of production asset declarations and app bundles. Do not imply NASA endorsement or that NASA evaluated this software. The images contain identifiable people; NASA's guidance flags privacy/publicity rights for commercial use and says retired employees may control use of their likenesses. Obtain appropriate clearance before any commercial, promotional, or broader redistribution use, and re-check the source record and current guidance before reuse.

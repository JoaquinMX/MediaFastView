# People analysis third-party notices

People analysis is built offline from OpenCV 4.13.0 and hnswlib 0.8.0. The app
statically links the selected OpenCV modules and includes the two ONNX models
listed in [model_manifest.json](model_manifest.json). Their original license
texts are shipped beside the model files.

- OpenCV 4.13.0 source and selected modules: Apache License 2.0. See
  `vendor/opencv/LICENSE` and `vendor/opencv/COPYRIGHT`.
- OpenCV DNN's bundled Protocol Buffers and FlatBuffers: see the original
  license texts in `vendor/opencv/third_party_licenses/`.
- hnswlib 0.8.0: MIT License. See `vendor/hnswlib/LICENSE`.
- YuNet 2023mar ONNX: MIT License. See `models/YUNET_LICENSE.txt`. YuNet is
  developed by Wei Wu, Hanyang Peng, and Shiqi Yu. The upstream model page asks
  users to cite “YuNet: A tiny millisecond-level face detector,” Machine
  Intelligence Research 20(5), 656–665 (2023).
- SFace 2021dec ONNX: Apache License 2.0. See `models/SFACE_LICENSE.txt`.
  OpenCV Zoo attributes the model to Yaoyao Zhong and the ONNX conversion to
  Chengrui Wang, and cites “SFace: Sigmoid-Constrained Hypersphere Loss for
  Robust Face Recognition.”

This package contains no face photos outside the MIT-licensed native test
fixture at `test/features/collections/data/people/largest_selfie.jpg`; that
fixture is attributed to the OpenCV Zoo YuNet example outputs directory.

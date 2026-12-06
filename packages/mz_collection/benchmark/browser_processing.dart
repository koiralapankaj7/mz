// The primitive JSON protocol is consumed by the release Chrome runner.
// ignore_for_file: avoid_print
import 'dart:convert';

import 'support/processing_workload.dart';

/// Runs identical direct-object scenarios without Flutter or rendered frames.
void main() => print(jsonEncode(runCollectionProcessing()));

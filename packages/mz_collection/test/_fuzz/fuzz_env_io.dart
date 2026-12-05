import 'dart:io';

/// The process environment variable [name] (VM tests).
String? fuzzEnvironment(String name) => Platform.environment[name];

// Honu's own volume (PRD PL-14), desktop only: the pod's Volume menu sets
// it, and every player (film, trailer, music) follows it. The TV layout
// leaves it at full; the TV or speaker does the rest.
import 'package:flutter/foundation.dart';

/// 0 to 1.
final appVolume = ValueNotifier<double>(1);

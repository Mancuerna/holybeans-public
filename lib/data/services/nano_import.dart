import 'package:flutter/services.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/domain/roaster_product.dart';

const nanoChannel = MethodChannel('holybeans/nano');

enum NanoAvailability {
  available,
  downloadable,
  downloading,
  unavailable,
  unknown,
  unsupported,
}

Future<NanoAvailability> nanoStatus() async {
  try {
    final status = await nanoChannel.invokeMethod<String>('status');
    return NanoAvailability.values.asNameMap()[status] ??
        NanoAvailability.unknown;
  } on MissingPluginException {
    return NanoAvailability.unsupported;
  } on PlatformException {
    return NanoAvailability.unknown;
  }
}

enum NanoNotice { skipped, empty, failed }

class NanoSuggestions {
  const NanoSuggestions.withFacts(this.facts) : notice = null;
  const NanoSuggestions.withNotice(NanoNotice this.notice) : facts = const {};

  final Map<String, NanoFact> facts;
  final NanoNotice? notice;
}

Future<NanoSuggestions> suggestNanoFacts(
  RoasterProduct product,
  NanoAvailability availability,
) async {
  final prompt = nanoPrompt(product);
  if (prompt == null) {
    return const NanoSuggestions.withNotice(NanoNotice.skipped);
  }
  try {
    if (availability == NanoAvailability.downloadable) {
      if (await nanoChannel.invokeMethod<bool>('download') != true) {
        return const NanoSuggestions.withNotice(NanoNotice.failed);
      }
    } else if (availability != NanoAvailability.available) {
      return const NanoSuggestions.withNotice(NanoNotice.failed);
    }
    final raw = await nanoChannel.invokeMethod<String>('generate', prompt);
    final facts = nanoFacts(product, raw ?? '');
    return facts.isEmpty
        ? const NanoSuggestions.withNotice(NanoNotice.empty)
        : NanoSuggestions.withFacts(facts);
  } on PlatformException {
    return const NanoSuggestions.withNotice(NanoNotice.failed);
  } on MissingPluginException {
    return const NanoSuggestions.withNotice(NanoNotice.failed);
  }
}

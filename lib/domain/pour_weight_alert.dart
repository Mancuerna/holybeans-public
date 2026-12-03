/// Predicts cumulative pour targets from accepted scale samples.
class PourWeightAlert {
  static const _reactionSeconds = 1.0;
  // Approximate the water still falling after the stream is cut.
  static const _residualFlowSeconds = 0.25;

  List<double> _targets = const [];
  double? _previous;
  int _next = 0;

  void configure(List<double> targets) {
    if (_targets.length == targets.length &&
        _targets.indexed.every((entry) => entry.$2 == targets[entry.$1])) {
      return;
    }
    _targets = List.unmodifiable(targets);
    reset();
  }

  void reset() {
    _next = 0;
    interrupt();
  }

  void interrupt() => _previous = null;

  bool sample(double weight, double? flow) {
    if (!weight.isFinite || weight < 0) {
      interrupt();
      return false;
    }
    final previous = _previous;
    _previous = weight;
    if (_next == _targets.length) return false;
    final target = _targets[_next];
    final reached = weight >= target;
    final usable =
        previous != null &&
        previous < target &&
        weight > previous &&
        flow != null &&
        flow.isFinite &&
        flow > 0;
    final cue =
        usable &&
        weight + flow * (_reactionSeconds + _residualFlowSeconds) >= target;
    if (reached || cue) {
      _next++;
      // A reconnect or a changed recipe can skip several goals at once.
      while (_next < _targets.length && weight >= _targets[_next]) {
        _next++;
      }
    }
    return cue;
  }
}

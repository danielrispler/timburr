import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/ui/cardio/replay_screen.dart';

void main() {
  test('a Mapbox load error says offline unless it is a refused token', () {
    const offline = 'Couldn\'t load the replay map. It needs a network connection for satellite imagery and terrain.';
    const refused = 'Mapbox refused the token, so the replay map can\'t load.';
    expect(replayLoadProblem('Failed to load tile: Unable to resolve host "api.mapbox.com"'), offline);
    expect(replayLoadProblem('HTTP status code 401'), refused);
    expect(replayLoadProblem('Forbidden'), refused);
    expect(replayLoadProblem('Invalid access token'), refused);
  });
}

import 'package:cupitor/google_signin_handoff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isGoogleSignInStart', () {
    test('true for the Patreon flow URLs', () {
      expect(
          isGoogleSignInStart(
              'https://accounts.google.com/o/oauth2/v2/auth?client_id=84775188414-3b1nvt8gl8nnsq5djedm232317js24ej.apps.googleusercontent.com&scope=openid%20email%20profile&response_type=id_token&gsiwebsdk=gis_attributes&redirect_uri=gis_transform&response_mode=form_post&origin=https%3A%2F%2Fwww.patreon.com'),
          isTrue);
      expect(
          isGoogleSignInStart(
              'https://accounts.google.com/v3/signin/identifier?flowName=GeneralOAuthFlow&redirect_uri=gis_transform&response_mode=form_post'),
          isTrue);
    });

    test('true for the other sign-in paths', () {
      for (final u in [
        'https://accounts.google.com/o/oauth2/auth?client_id=x',
        'https://accounts.google.com/signin/oauth/consent?x=1',
        'https://accounts.google.com/ServiceLogin?continue=x',
        'https://accounts.google.com/AccountChooser',
        'https://accounts.google.com/gsi/select?client_id=x&ux_mode=popup&origin=https://www.patreon.com',
      ]) {
        expect(isGoogleSignInStart(u), isTrue, reason: u);
      }
    });

    test('false for other accounts.google.com pages', () {
      for (final u in [
        'https://accounts.google.com/RotateCookiesPage?origin=x',
        'https://accounts.google.com/o/oauth2/v2/auth?client_id=x&prompt=none',
        'https://accounts.google.com/CheckCookie?continue=x',
        'https://accounts.google.com/ListAccounts?gpsia=1',
        'https://accounts.google.com/gsi/client',
        'https://accounts.google.com/gsi/status?client_id=x',
      ]) {
        expect(isGoogleSignInStart(u), isFalse, reason: u);
      }
    });

    test('false for other hosts and bad input', () {
      expect(isGoogleSignInStart('https://www.patreon.com/login'), isFalse);
      expect(isGoogleSignInStart('https://www.google.com/o/oauth2/v2/auth'), isFalse);
      expect(isGoogleSignInStart('https://evil.com/?u=accounts.google.com/o/oauth2/auth'), isFalse);
      expect(isGoogleSignInStart('http://accounts.google.com/o/oauth2/auth'), isFalse);
      expect(isGoogleSignInStart(''), isFalse);
    });
  });

  group('GoogleSignInHandoff', () {
    const signIn = 'https://accounts.google.com/o/oauth2/v2/auth?x=1';
    final view = Object();

    test('asks, then stays quiet for the rest of the flow on that site', () {
      final h = GoogleSignInHandoff();
      expect(h.shouldAsk(view, signIn), isTrue);
      h.continueHere(view, 'https://www.patreon.com/login');
      expect(h.shouldAsk(view, signIn), isFalse);
      expect(h.shouldAsk(view, 'https://accounts.google.com/v3/signin/identifier'), isFalse);
      expect(h.shouldAsk(view, 'https://www.patreon.com/home'), isFalse);
    });

    test('asks again after the view moves to another site', () {
      final h = GoogleSignInHandoff();
      h.continueHere(view, 'https://www.patreon.com/login');
      expect(h.shouldAsk(view, 'https://example.org/'), isFalse);
      expect(h.shouldAsk(view, signIn), isTrue);
    });

    test("Google's own hosts on the way keep the answer", () {
      final h = GoogleSignInHandoff();
      h.continueHere(view, 'https://www.patreon.com/login');
      expect(h.shouldAsk(view, 'https://accounts.youtube.com/accounts/SetSID'), isFalse);
      expect(h.shouldAsk(view, 'https://accounts.google.co.in/accounts/SetSID'), isFalse);
      expect(h.shouldAsk(view, 'https://myaccount.google.com/'), isFalse);
      expect(h.shouldAsk(view, signIn), isFalse);
    });

    test('a closed view is forgotten', () {
      final h = GoogleSignInHandoff();
      final gone = Object();
      h.continueHere(gone, 'https://www.patreon.com/login');
      h.sentAway(gone);
      h.forget(gone);
      expect(h.shouldAsk(gone, signIn), isTrue);
      expect(h.takePending(), isNull);
    });

    test('Google and YouTube count as Google sites; others do not', () {
      for (final h in ['www.google.com', 'google.com', 'm.youtube.com',
          'youtube.com', 'www.google.co.in', 'www.google.de', 'accounts.google.com']) {
        expect(isGoogleAccountHost(h), isTrue, reason: h);
      }
      for (final h in ['www.patreon.com', 'filmot.com', 'notgoogle.com',
          'google.com.evil.org', 'youtube.com.example.net', '']) {
        expect(isGoogleAccountHost(h), isFalse, reason: h);
      }
    });

    test('one view answering does not silence another', () {
      final h = GoogleSignInHandoff();
      h.continueHere(view, 'https://www.patreon.com/login');
      expect(h.shouldAsk(Object(), signIn), isTrue);
    });

    test('pending is handed out once', () {
      final h = GoogleSignInHandoff();
      expect(h.takePending(), isNull);
      h.sentAway(view);
      expect(identical(h.takePending(), view), isTrue);
      expect(h.takePending(), isNull);
    });

    test('forget drops a view', () {
      final h = GoogleSignInHandoff();
      h.sentAway(view);
      h.forget(view);
      expect(h.takePending(), isNull);
    });
  });
}

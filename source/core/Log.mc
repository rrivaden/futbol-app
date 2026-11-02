import Toybox.Lang;
import Toybox.System;
// Log lines: "<level>/<tag>: <msg>" via System.println (design: Error
// Handling, logging). They reach GARMIN/APPS/LOGS/<APP>.TXT only when that
// file exists on the watch.
//
// e/w/i are present in every build, so errors still print in release. d is a
// (:debug)/(:release) pair: the release body is empty. Callers that build an
// expensive message should wrap the call in their own (:debug) helper so the
// string is not built in release either.
module Log {
    function e(tag as String, msg as String) as Void {
        System.println("E/" + tag + ": " + msg);
    }
    function w(tag as String, msg as String) as Void {
        System.println("W/" + tag + ": " + msg);
    }
    function i(tag as String, msg as String) as Void {
        System.println("I/" + tag + ": " + msg);
    }
    (:debug)
    function d(tag as String, msg as String) as Void {
        System.println("D/" + tag + ": " + msg);
    }
    (:release)
    function d(tag as String, msg as String) as Void {
    }
}

#import <Foundation/Foundation.h>

#import "exteria_session.h"

/* the reports of the app's own failures, which go to the developer in a private message from the account of the
   person; a crash the app recorded in its log before it died */

/* looks for crashes the log holds that were not told yet, a little after the screens start, and sends them */
void ExteriaProblemReportsStart(ExteriaSession *session);
/* what a report is headed with: the version and the build, the processor, the system and the model of the phone; also shown in the settings */
NSString *ExteriaProblemReportHeader(void);
/* the account is the developer's own, so a report to the developer would go to itself */
BOOL ExteriaProblemReportIsDeveloper(ExteriaSession *session);
/* sends a zip to the developer as a file (to the saved messages when the account is the developer's), whatever the crash report switch says; completion gets a localized error key or nil on success */
void ExteriaProblemReportSendArchive(ExteriaSession *session, NSString *path, void (^completion)(NSString *failureKey));

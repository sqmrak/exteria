#include "test_util.h"
#include "exteria_team.h"

#include <string.h>

int main(void) {
    static const int64_t expected[] = {
        INT64_C(558269829), INT64_C(5561372449), INT64_C(6198068395), INT64_C(8510741400),
        INT64_C(6392973712), INT64_C(5191291829), INT64_C(5586697397), INT64_C(7118797604),
        INT64_C(1415625115), INT64_C(588487063), INT64_C(8190976381), INT64_C(749971450),
        INT64_C(5780958694), INT64_C(8822867512), INT64_C(1971667839), INT64_C(564935517),
        INT64_C(7061345548), INT64_C(7801631734)
    };
    size_t official = 0;
    CHECK(exteria_team_member_for_id(0) == NULL);
    CHECK(exteria_team_member_for_id(-1) == NULL);
    CHECK(exteria_team_member_at(exteria_team_member_count()) == NULL);
    CHECK_EQ_INT(exteria_team_marks(EXTERIA_TEAM_LEAD_ID), ExteriaMarkLead | ExteriaMarkSenko);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(5390055485)), ExteriaMarkDeveloper | ExteriaMarkM3Designer);
    CHECK(exteria_team_is_developer(EXTERIA_TEAM_LEAD_ID));
    CHECK(exteria_team_is_developer(INT64_C(8510741400)));
    CHECK_EQ_INT(exteria_team_marks(INT64_C(8510741400)), ExteriaMarkDeveloper | ExteriaMarkOfficialTester);
    /* a person taken off the list keeps no mark */
    CHECK_EQ_INT(exteria_team_marks(INT64_C(659976684)), 0);
    CHECK(exteria_team_member_for_id(INT64_C(659976684)) == NULL);
    /* the testers who came back or joined wear the plain official mark */
    CHECK_EQ_INT(exteria_team_marks(INT64_C(8190976381)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(749971450)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(8386200629)), 0);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(8256044236)), 0);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(8796163695)), ExteriaMarkDeveloper);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(564935517)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(7061345548)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(7801631734)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(5780958694)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(8822867512)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(1971667839)), ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(1415625115)), ExteriaMarkOfficialTester | ExteriaMarkFlawSeer);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(558269829)), ExteriaMarkOfficialTester | ExteriaMarkFlawSeer);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(5586697397)), ExteriaMarkOfficialTester | ExteriaMarkFlawSeer);
    /* merwleem wears the bug hunter in place of the promotion mark */
    CHECK_EQ_INT(exteria_team_marks(INT64_C(7118797604)), ExteriaMarkOfficialTester | ExteriaMarkManager | ExteriaMarkBugHunter);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(6233584668)), ExteriaMarkDeveloper);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(588487063)), ExteriaMarkDeveloper | ExteriaMarkOfficialTester);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(5805414308)), 0);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(6459976684)), 0);
    CHECK_EQ_INT(exteria_team_marks(INT64_C(5153994027)), 0);
    for (size_t i = 0; i < exteria_team_member_count(); ++i) {
        const exteria_team_member *member = exteria_team_member_at(i);
        CHECK(member && member->id > 0 && member->username);
        CHECK(exteria_team_member_for_id(member->id) == member);
        if (member->official_list) {
            CHECK(official < sizeof(expected) / sizeof(expected[0]));
            if (official < sizeof(expected) / sizeof(expected[0])) CHECK(member->id == expected[official]);
            ++official;
            CHECK(member->marks & ExteriaMarkOfficialTester);
        } else CHECK(!(member->marks & ExteriaMarkOfficialTester));
        for (size_t j = 0; j < i; ++j) {
            const exteria_team_member *other = exteria_team_member_at(j);
            CHECK(member->id != other->id);
            CHECK(!member->username[0] || strcmp(member->username, other->username) != 0);
        }
    }
    CHECK_EQ_INT(exteria_team_marks(INT64_C(8604942411)), ExteriaMarkVideoFix);
    CHECK(!exteria_team_is_developer(INT64_C(8604942411)));
    CHECK_EQ_INT(official, sizeof(expected) / sizeof(expected[0]));
    return test_finish("test_team");
}

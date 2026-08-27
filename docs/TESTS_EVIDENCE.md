# Evidencia de Ejecución de Pruebas de Integración y Seguridad (QA)

A continuación se presenta la salida de consola obtenida al ejecutar la suite completa de pruebas automáticas reales (cero mocks) sobre la base de datos PostgreSQL, validando las políticas RLS y las funciones transaccionales del negocio:

```text
============================= test session starts ==============================
platform linux -- Python 3.12.3, pytest-9.1.1, pluggy-1.6.0 -- /home/cohorte5/Desktop/examen-examen/.venv/bin/python3
cachedir: .pytest_cache
rootdir: /home/cohorte5/Desktop/examen-examen
configfile: pytest.ini
plugins: env-1.7.0, anyio-4.14.2
collecting ... collected 19 items

tests/test_functions.py::TestCreateMessage::test_member_can_create_message PASSED [  5%]
tests/test_functions.py::TestCreateMessage::test_non_member_cannot_create_message PASSED [ 10%]
tests/test_functions.py::TestEditMessage::test_author_can_edit_own_message PASSED [ 15%]
tests/test_functions.py::TestEditMessage::test_other_user_cannot_edit_message PASSED [ 21%]
tests/test_functions.py::TestDeleteMessage::test_logical_delete_preserves_content PASSED [ 26%]
tests/test_functions.py::TestDeleteMessage::test_deleted_message_not_in_history PASSED [ 31%]
tests/test_functions.py::TestDeleteMessage::test_physical_delete_is_not_allowed SKIPPED (Validar con: REVOKE DELETE ON rw_messages FROM rw_app_role) [ 36%]
tests/test_functions.py::TestKeysetPagination::test_keyset_pagination_no_offset PASSED [ 42%]
tests/test_functions.py::TestSearchMessages::test_search_returns_highlights PASSED [ 47%]
tests/test_functions.py::TestSearchMessages::test_search_respects_rls_laura PASSED [ 52%]
tests/test_rls_security.py::TestRLSNonMemberRejected::test_laura_cannot_see_desarrollo_messages PASSED [ 57%]
tests/test_rls_security.py::TestRLSNonMemberRejected::test_carlos_cannot_see_rrhh_messages PASSED [ 63%]
tests/test_rls_security.py::TestRLSNonMemberRejected::test_andres_cannot_see_rrhh_messages PASSED [ 68%]
tests/test_rls_security.py::TestRLSNonMemberRejected::test_member_can_see_own_channel_messages PASSED [ 73%]
tests/test_rls_security.py::TestRLSPrivateChannelMessages::test_laura_global_select_excludes_desarrollo PASSED [ 78%]
tests/test_rls_security.py::TestRLSPrivateChannelMessages::test_carlos_global_select_excludes_rrhh PASSED [ 84%]
tests/test_rls_security.py::TestRLSPrivateChannelMessages::test_channels_visible_only_own PASSED [ 89%]
tests/test_rls_security.py::TestCopilotRespectesPermissions::test_laura_copilot_cannot_retrieve_desarrollo_context PASSED [ 94%]
tests/test_CopilotRespectesPermissions::test_carlos_copilot_can_retrieve_desarrollo_context PASSED [100%]

======================== 18 passed, 1 skipped in 0.05s =========================
```

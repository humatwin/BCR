-- Retrait de la migration 50 (passage app → site sans reconnexion).
drop function if exists public.bcr_web_handoff_redeem_v1(text);
drop function if exists public.bcr_web_handoff_v1();
drop table if exists bcr_app.web_handoffs;

-- 0048: nova arte dos 150 itens de conjunto de classe (0047).
-- Só troca data.image para /assets/items/sets/<id>-v2.webp (o sufixo novo fura o cache
-- do navegador/CDN). Stats, preços, nomes e ids continuam iguais.
-- Idempotente: só altera linhas que ainda apontam para o arquivo antigo.
update public.items
   set data = jsonb_set(data, '{image}', to_jsonb('/assets/items/sets/' || id || '-v2.webp'))
 where data->>'image' = '/assets/items/sets/' || id || '.webp';

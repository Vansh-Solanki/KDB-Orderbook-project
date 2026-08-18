/ Phase B.2/B.3: book-state schema and update logic. Two implementations are
/ provided on purpose: a simple, obviously-correct per-row baseline, and a
/ vectorized per-message batch version, so the batch version's output and
/ timing can be checked against the baseline rather than trusted blind.
/ Usage: q reconstruct.q -raw <path-to-saved-rawEvents> [-q]
/ Produces globals: bidBook, askBook (from the batch replay, the one that
/ "wins" and is used downstream), plus timing/comparison output on stdout.

emptyBook:([price:`float$()] size:`float$())

/ ---------------------------------------------------------------------
/ Simple per-row baseline (B.3): walk every individual update row, in
/ (seq;subSeq) order, applying it on its own. No explicit dedup step is
/ needed here -- applying rows strictly in order and always overwriting
/ (delete-then-reinsert) the target price naturally gives last-write-wins.
/ ---------------------------------------------------------------------
applyRowSimple:{[sd;p;s]
  tbl:$[sd=`bid;`bidBook;`askBook];
  delete from tbl where price=p;
  if[s>0f; tbl upsert ([price:enlist p] size:enlist s)];
  }

replaySimple:{[raw]
  bidBook::emptyBook;
  askBook::emptyBook;
  st:.z.T;
  applyRowSimple'[raw`side;raw`price;raw`size];
  (.z.T-st; `bidBook`askBook!(bidBook;askBook))
  }

/ ---------------------------------------------------------------------
/ Vectorized batch version (B.3): process one wire message at a time
/ (unavoidable -- the book is stateful across messages), but within a
/ message, dedupe by (side;price) keeping the highest (seq;subSeq) row
/ -- i.e. the last row in table order, since raw is pre-sorted -- BEFORE
/ splitting into upsert/delete sets, then apply each side's upserts and
/ deletes as a single vectorized call instead of row-by-row.
/ Also tracks the B.4a safeguard: deletes that target a price not
/ currently resting in the book (should be near zero).
/ ---------------------------------------------------------------------
deleteMissingCount:0

applyMsgBatch:{[msg]
  deduped:0!select size:last size by side,price from msg;
  ups:deduped where deduped[`size]>0f;
  dels:deduped where deduped[`size]=0f;
  bidUps:select price,size from ups where side=`bid;
  askUps:select price,size from ups where side=`offer;
  if[count bidUps; `bidBook upsert bidUps];
  if[count askUps; `askBook upsert askUps];
  bidDel:exec price from dels where side=`bid;
  askDel:exec price from dels where side=`offer;
  if[count bidDel;
    existing:exec price from bidBook;
    deleteMissingCount+:sum not bidDel in existing;
    delete from `bidBook where price in bidDel;
   ];
  if[count askDel;
    existing:exec price from askBook;
    deleteMissingCount+:sum not askDel in existing;
    delete from `askBook where price in askDel;
   ];
  }

replayBatch:{[raw]
  bidBook::emptyBook;
  askBook::emptyBook;
  deleteMissingCount::0;
  grp:group raw`seq;
  st:.z.T;
  applyMsgBatch each {[r;idx] r idx}[raw] each grp;
  (.z.T-st; `bidBook`askBook!(bidBook;askBook); deleteMissingCount)
  }

/ ---------------------------------------------------------------------
cliArgs:.z.x;
rawFlagPos:cliArgs?"-raw";
rawPath:$[rawFlagPos<count cliArgs; cliArgs rawFlagPos+1; "data/rawEvents"];
pr:{-1 x;}
pr "[reconstruct] loading raw events from ",rawPath;
rawEvents:get hsym `$rawPath;
pr "[reconstruct] rawEvents rows: ",string count rawEvents;

pr "[reconstruct] running simple per-row baseline...";
simpleResult:replaySimple rawEvents;
pr "[reconstruct] simple baseline time: ",string simpleResult 0;
simpleBooks:simpleResult 1;
pr "[reconstruct] simple bidBook rows: ",string count simpleBooks`bidBook;
pr "[reconstruct] simple askBook rows: ",string count simpleBooks`askBook;

pr "[reconstruct] running vectorized batch version...";
batchResult:replayBatch rawEvents;
pr "[reconstruct] batch version time: ",string batchResult 0;
batchBooks:batchResult 1;
pr "[reconstruct] batch bidBook rows: ",string count batchBooks`bidBook;
pr "[reconstruct] batch askBook rows: ",string count batchBooks`askBook;
dmc:batchResult 2;
pr "[reconstruct] delete-on-nonexistent-key count: ",string dmc;

bidMatch:(`price xasc simpleBooks[`bidBook])~(`price xasc batchBooks[`bidBook]);
askMatch:(`price xasc simpleBooks[`askBook])~(`price xasc batchBooks[`askBook]);
pr "[reconstruct] bidBook simple==batch: ",string bidMatch;
pr "[reconstruct] askBook simple==batch: ",string askMatch;

bidBook:batchBooks`bidBook;
askBook:batchBooks`askBook;

pr "[reconstruct] final bidBook rows: ",string count bidBook;
pr "[reconstruct] final askBook rows: ",string count askBook;
bb:max exec price from bidBook;
ba:min exec price from askBook;
pr "[reconstruct] best bid: ",string bb;
pr "[reconstruct] best ask: ",string ba;

(hsym `$"data/bidBook") set bidBook;
(hsym `$"data/askBook") set askBook;
pr "[reconstruct] saved bidBook/askBook to data/";

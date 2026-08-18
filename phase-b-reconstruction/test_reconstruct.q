emptyBook:([price:`float$()] size:`float$())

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

/ synthetic raw table: 3 messages (seq 0,1,2), mirroring real column set
raw:([] seq:0 0 0 0 1 1 1 2 2;
        subSeq:0 1 2 3 0 1 2 0 1;
        side:`bid`bid`offer`offer`bid`bid`offer`bid`bid;
        price:100 99 101 102 100 99 101.5 100 100f;
        size:1 2 1 1 5 0 3 7 9f)

r:replayBatch raw
show r 1
-1 "deleteMissingCount=",string r 2;

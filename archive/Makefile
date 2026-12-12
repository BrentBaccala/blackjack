# blackjack cgi

CSRCS = bjcount.c util.c

COBJS = $(CSRCS:.c=.o)

HEADERS = bj.h

CC = gcc
CFLAGS = -g  -Wall
#LIBS= -L/usr/ucblib -lucb

BJ=blackjack

all: install

bjc: $(COBJS) $(HEADERS)
	$(CC) $(CFLAGS) -o bjc $(COBJS) $(LIBS)  

tags:
	etags $(CSRCS) bj.h

install: bjc
	ln -s bjc playbj.cgi

tar:
	(cd ..;	tar -czvf $(BJ)/$(BJ).tgz $(BJ)/*.[ch] $(BJ)/Makefile \
	 $(BJ)/images $(BJ)/index.html $(BJ)/.htaccess $(BJ)/start_bj.cgi;)

depend:
	makedepend $(CSRCS)

# DO NOT DELETE THIS LINE -- make depend depends on it.


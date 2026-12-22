#!/bin/bash
# title: LM Studio models
# output: window
# when: have_lmstudio
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
lms ls 2>&1
echo; echo "On disk: $(hk "$(size_k "$HOME/.lmstudio/models")") in ~/.lmstudio/models"

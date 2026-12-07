/*
 *  Copyright 2023 CEA*
 *  *Commissariat a l'Energie Atomique et aux Energies Alternatives (CEA)
 *  Copyright 2025 Inria, Universite Grenoble-Alpes, TIMA
 *
 *  SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
 *
 *  Licensed under the Solderpad Hardware License v 2.1 (the “License”); you
 *  may not use this file except in compliance with the License, or, at your
 *  option, the Apache License version 2.0. You may obtain a copy of the
 *  License at
 *
 *  https://solderpad.org/licenses/SHL-2.1/
 *
 *  Unless required by applicable law or agreed to in writing, any work
 *  distributed under the License is distributed on an “AS IS” BASIS, WITHOUT
 *  WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
 *  License for the specific language governing permissions and limitations
 *  under the License.
 */
/*
 *  Authors       : Cesar Fuguet
 *  Creation Date : April, 2021
 *  Description   : HPDcache Miss Handler
 *  History       :
 */
module hpdcache_miss_handler
//  {{{
import hpdcache_pkg::*;
//  Parameters
//  {{{
#(
    parameter hpdcache_cfg_t HPDcacheCfg = '0,
    parameter bit CriticalWordFirst = 1'b0,

    parameter type hpdcache_nline_t = logic,
    parameter type hpdcache_set_t = logic,
    parameter type hpdcache_tag_t = logic,
    parameter type hpdcache_word_t = logic,
    parameter type hpdcache_cl_user_t = logic,

    parameter type hpdcache_way_vector_t = logic,
    parameter type hpdcache_way_t = logic,

    parameter type hpdcache_dir_entry_t = logic,

    parameter type hpdcache_refill_data_t = logic,
    parameter type hpdcache_refill_user_t = logic,

    parameter type hpdcache_req_data_t = logic,
    parameter type hpdcache_req_user_t = logic,
    parameter type hpdcache_req_be_t = logic,
    parameter type hpdcache_req_offset_t = logic,
    parameter type hpdcache_req_sid_t = logic,
    parameter type hpdcache_req_tid_t = logic,

    parameter type hpdcache_req_t = logic,
    parameter type hpdcache_rsp_t = logic,

    parameter type hpdcache_mem_id_t = logic,
    parameter type hpdcache_mem_req_t = logic,
    parameter type hpdcache_mem_resp_r_t = logic
)
//  }}}

//  Ports
//  {{{
(
    input  logic                  clk_i,
    input  logic                  rst_ni,

    //      Global control signals
    //      {{{
    output logic                  mshr_empty_o,
    output logic                  mshr_full_o,
    //      }}}

    //      Configuration signals
    //      {{{
    input  logic                  cfg_prefetch_updt_sel_victim_i,
    //      }}}

    //      CHECK interface
    //      {{{
    input  logic                  mshr_check_i,
    input  hpdcache_req_offset_t  mshr_check_offset_i,
    input  hpdcache_nline_t       mshr_check_nline_i,
    output logic                  mshr_check_hit_o,
    //      }}}

    //      MISS interface
    //      {{{
    //          MISS request interface
    output logic                  mshr_alloc_ready_o,
    input  logic                  mshr_alloc_i,
    input  logic                  mshr_alloc_cs_i,
    input  hpdcache_nline_t       mshr_alloc_nline_i,
    output logic                  mshr_alloc_full_o,
    output logic                  mshr_alloc_cbuf_full_o,
    input  hpdcache_req_tid_t     mshr_alloc_tid_i,
    input  hpdcache_req_sid_t     mshr_alloc_sid_i,
    input  hpdcache_word_t        mshr_alloc_word_i,
    input  hpdcache_way_vector_t  mshr_alloc_victim_way_i,
    input  logic                  mshr_alloc_need_rsp_i,
    input  logic                  mshr_alloc_is_prefetch_i,
    input  logic                  mshr_alloc_wback_i,
    input  logic                  mshr_alloc_dirty_i,
    input  hpdcache_req_data_t    mshr_alloc_wdata_i,
    input  hpdcache_req_user_t    mshr_alloc_wuser_i,
    input  hpdcache_req_be_t      mshr_alloc_be_i,

    //          REFILL MISS / Invalidation interface
    input  logic                  refill_req_ready_i,
    output logic                  refill_req_valid_o,
    output logic                  refill_is_error_o,
    output logic                  refill_busy_o,
    output logic                  refill_updt_sel_victim_o,
    output hpdcache_set_t         refill_set_o,
    output hpdcache_way_vector_t  refill_way_o,
    output hpdcache_dir_entry_t   refill_dir_entry_o,
    output logic                  refill_write_dir_o,
    output logic                  refill_write_data_o,
    output hpdcache_refill_user_t refill_user_o,
    output hpdcache_refill_data_t refill_data_o,
    output hpdcache_word_t        refill_word_o,
    output hpdcache_nline_t       refill_nline_o,
    output logic                  refill_updt_rtab_o,

    output logic                  inval_check_dir_o,
    output logic                  inval_write_dir_o,
    output hpdcache_nline_t       inval_nline_o,
    input  logic                  inval_hit_i,

    //          REFILL core response interface
    input  logic                  early_rsp_block_i,
    output logic                  refill_core_rsp_valid_o,
    output hpdcache_rsp_t         refill_core_rsp_o,
    //      }}}

    //      MEMORY interface
    //      {{{
    input  logic                  mem_req_ready_i,
    output logic                  mem_req_valid_o,
    output hpdcache_mem_req_t     mem_req_o,

    output logic                  mem_resp_ready_o,
    input  logic                  mem_resp_valid_i,
    input  hpdcache_mem_resp_r_t  mem_resp_i,
    input  logic                  mem_resp_inval_i,
    input  hpdcache_nline_t       mem_resp_inval_nline_i
    //      }}}
);
//  }}}

    //  Declaration of constants and types
    //  {{{
    localparam hpdcache_uint REFILL_REQ_RATIO = HPDcacheCfg.u.accessWords /
                                                HPDcacheCfg.u.reqWords;
    localparam hpdcache_uint REFILL_LAST_CHUNK_WORD = HPDcacheCfg.u.clWords -
                                                      HPDcacheCfg.u.accessWords;
    localparam hpdcache_uint ACCESS_MEM_RATIO = hpdcache_ceil_div(HPDcacheCfg.accessWidth, HPDcacheCfg.u.memDataWidth);

    //  Streaming refills: write each chunk of a refill into the cache as soon as it arrives,
    //  rather than once the whole cacheline is buffered. The refill holds the cache pipeline from
    //  its first chunk to its last, so this is only done in read-only caches (no write-through nor
    //  write-back): their pipeline has no dirty data to evict for memory to make progress.
    localparam bit REFILL_STREAM = !HPDcacheCfg.u.wtEn && !HPDcacheCfg.u.wbEn;
    localparam bit REFILL_SAME_WIDTH_STREAM =
        REFILL_STREAM && HPDcacheCfg.u.memDataWidth == HPDcacheCfg.accessWidth;
    localparam bit REFILL_BYPASS = REFILL_SAME_WIDTH_STREAM && HPDcacheCfg.u.refillFifoDepth == 0;
    // Allow simultaneous push and pop even when both startup beats are buffered.
    localparam bit REFILL_ELASTIC =
        REFILL_SAME_WIDTH_STREAM && HPDcacheCfg.u.refillFifoDepth == 2;
    //  Widths of the error bits travelling with refill data: one per memory flit, replicated per
    //  access when a flit holds several
    localparam int unsigned REFILL_ERR_WR_WIDTH =
        (HPDcacheCfg.u.memDataWidth > HPDcacheCfg.accessWidth) ?
            HPDcacheCfg.u.memDataWidth / HPDcacheCfg.accessWidth : 1;
    localparam int unsigned REFILL_ERR_RD_WIDTH = ACCESS_MEM_RATIO;

    function automatic logic [HPDcacheCfg.u.wordUserWidth-1:0] and_reduce_user (
        input logic [(HPDcacheCfg.u.wordUserWidth*ACCESS_MEM_RATIO)-1:0] ruser
    );
        logic [HPDcacheCfg.u.wordUserWidth-1:0] result;
        int i, j;
        result = '1;
        for (j = 0; j < ACCESS_MEM_RATIO; j++) begin
            for (i = 0; i < HPDcacheCfg.u.wordUserWidth; i++) begin
                result[i] &= ruser[j*HPDcacheCfg.u.wordUserWidth + i];
            end
        end
        return result;
    endfunction

    typedef enum logic {
        MISS_REQ_IDLE = 1'b0,
        MISS_REQ_SEND = 1'b1
    } miss_req_fsm_e;

    typedef enum {
        REFILL_IDLE,
        REFILL_WRITE,
        REFILL_WRITE_DIR,
        REFILL_INVAL
    } refill_fsm_e;

    typedef struct packed {
        hpdcache_mem_error_e r_error;
        hpdcache_mem_id_t    r_id;
        logic                is_inval;
        hpdcache_nline_t     inval_nline;
    } mem_resp_metadata_t;

    typedef logic [HPDcacheCfg.mshrWayWidth-1:0] mshr_way_t;
    typedef logic [HPDcacheCfg.mshrSetWidth-1:0] mshr_set_t;

    typedef logic [HPDcacheCfg.cbufEntryWidth-1:0] cbuf_id_t;
    //  }}}

    //  Declaration of internal signals and registers
    //  {{{
    miss_req_fsm_e           miss_req_fsm_q, miss_req_fsm_d;
    mshr_way_t               mshr_alloc_way_q, mshr_alloc_way_d;
    hpdcache_nline_t         mshr_alloc_nline_q;

    refill_fsm_e             refill_fsm_q, refill_fsm_d;
    hpdcache_set_t           refill_set_q;
    hpdcache_tag_t           refill_tag_q;
    hpdcache_way_t           refill_way_q;
    hpdcache_req_sid_t       refill_sid_q;
    hpdcache_req_tid_t       refill_tid_q;
    hpdcache_word_t          refill_cnt_q, refill_cnt_d;
    hpdcache_word_t          refill_start_word_q, refill_first_word;
    logic                    refill_need_rsp_q;
    logic                    refill_is_prefetch_q;
    logic                    refill_wback_q;
    logic                    refill_dirty_q;
    hpdcache_req_data_t      refill_dirty_wdata_q;
    hpdcache_req_user_t      refill_dirty_wuser_q;
    hpdcache_req_be_t        refill_dirty_be_q;
    hpdcache_word_t          refill_core_rsp_word_q;
    hpdcache_way_t           refill_way;
    logic                    refill_dirty;
    logic                    refill_dirty_valid;
    hpdcache_req_data_t      refill_dirty_wdata;
    hpdcache_req_user_t      refill_dirty_wuser;
    hpdcache_req_be_t        refill_dirty_be;

    mem_resp_metadata_t      refill_fifo_resp_meta_wdata, refill_fifo_resp_meta_rdata;
    logic                    refill_fifo_resp_meta_w, refill_fifo_resp_meta_wok;
    logic                    refill_fifo_resp_meta_r, refill_fifo_resp_meta_rok;

    logic                    refill_fifo_resp_data_w, refill_fifo_resp_data_wok;
    hpdcache_refill_data_t   refill_fifo_resp_data_rdata;
    logic [(HPDcacheCfg.u.wordUserWidth*ACCESS_MEM_RATIO)-1:0] refill_fifo_resp_data_ruser;
    logic                    refill_fifo_resp_data_r;
    logic                    refill_fifo_resp_data_rok;

    //  streaming refills: error of the chunk at the head of the data FIFO, errors of the chunks
    //  of the current refill (including the current one), and the first flit of a response
    logic                    refill_chunk_err;
    logic                    refill_stream_err;
    logic                    refill_err_q, refill_err_d;
    logic                    mem_resp_first_q;

    logic                    refill_core_rsp_valid;
    hpdcache_req_data_t      refill_core_rsp_rdata;
    hpdcache_req_user_t      refill_core_rsp_ruser;
    hpdcache_req_sid_t       refill_core_rsp_sid;
    hpdcache_req_tid_t       refill_core_rsp_tid;
    logic                    refill_core_rsp_error;
    hpdcache_word_t          refill_core_rsp_word;
    hpdcache_rsp_t           refill_core_rsp;

    hpdcache_set_t           mshr_check_set;
    hpdcache_tag_t           mshr_check_tag;
    logic                    mshr_alloc;
    logic                    mshr_alloc_cs;
    hpdcache_way_t           mshr_alloc_victim_way;
    cbuf_id_t                mshr_alloc_cbuf_id;
    logic                    mshr_ack;
    logic                    mshr_ack_cs;
    mshr_set_t               mshr_ack_set;
    mshr_way_t               mshr_ack_way;
    hpdcache_set_t           mshr_ack_cache_set;
    hpdcache_way_t           mshr_ack_cache_way;
    hpdcache_tag_t           mshr_ack_cache_tag;
    hpdcache_req_sid_t       mshr_ack_src_id;
    hpdcache_req_tid_t       mshr_ack_req_id;
    hpdcache_word_t          mshr_ack_word;
    logic                    mshr_ack_need_rsp;
    logic                    mshr_ack_is_prefetch;
    logic                    mshr_ack_wback;
    logic                    mshr_ack_dirty;
    cbuf_id_t                mshr_ack_cbuf_id;
    hpdcache_req_data_t      mshr_ack_wdata;
    hpdcache_req_user_t      mshr_ack_wuser;
    hpdcache_req_be_t        mshr_ack_be;
    logic                    mshr_empty;
    //  }}}

    //  Miss Request FSM
    //  {{{
    always_comb
    begin : miss_req_fsm_comb
        mshr_alloc_ready_o = 1'b0;
        mshr_alloc         = 1'b0;
        mshr_alloc_cs      = 1'b0;
        mem_req_valid_o    = 1'b0;

        miss_req_fsm_d     = miss_req_fsm_q;

        unique case (miss_req_fsm_q)
            MISS_REQ_IDLE: begin
                mshr_alloc_ready_o = 1'b1;
                mshr_alloc         = mshr_alloc_i;
                mshr_alloc_cs      = mshr_alloc_cs_i;
                if (mshr_alloc_i) begin
                    miss_req_fsm_d = MISS_REQ_SEND;
                end else begin
                    miss_req_fsm_d = MISS_REQ_IDLE;
                end
            end
            MISS_REQ_SEND: begin
                mem_req_valid_o = 1'b1;
                if (mem_req_ready_i) begin
                    miss_req_fsm_d = MISS_REQ_IDLE;
                end else begin
                    miss_req_fsm_d = MISS_REQ_SEND;
                end
            end
        endcase
    end

    localparam int atomSz = (HPDcacheCfg.u.wordWidth < 8) ? HPDcacheCfg.u.wordWidth : 8;
    localparam hpdcache_uint REFILL_REQ_SIZE = $clog2(HPDcacheCfg.u.memDataWidth / atomSz);
    localparam hpdcache_uint REFILL_REQ_LEN = HPDcacheCfg.clWidth / HPDcacheCfg.u.memDataWidth;

    // Start at a complete cache access (for example both beats of a CHERI capability).
    // WRAP lengths are restricted by AXI. Accesses assembled from multiple beats must
    // begin on a chunk boundary so that the existing refill FIFO can assemble them.
    localparam bit REFILL_WRAP = CriticalWordFirst &&
        (REFILL_REQ_LEN inside {2, 4, 8, 16}) &&
        (HPDcacheCfg.accessWidth < HPDcacheCfg.clWidth) &&
        (HPDcacheCfg.accessWidth >= HPDcacheCfg.u.memDataWidth) &&
        (HPDcacheCfg.accessWidth % HPDcacheCfg.u.memDataWidth == 0);

    function automatic hpdcache_word_t critical_refill_word (
        input hpdcache_word_t word_idx,
        input logic need_rsp, dirty, prefetch
    );
        if (REFILL_WRAP && need_rsp && !dirty && !prefetch)
            return hpdcache_word_t'((hpdcache_uint'(word_idx) / HPDcacheCfg.u.accessWords) *
                                    HPDcacheCfg.u.accessWords);
        return '0;
    endfunction

    hpdcache_word_t miss_start_word_q;
    logic early_rsp_sent;
    assign mem_req_o.mem_req_addr = {
        mshr_alloc_nline_q,
        HPDcacheCfg.clOffsetWidth'(hpdcache_uint'(miss_start_word_q) * (HPDcacheCfg.u.wordWidth / atomSz))
    };
    assign mem_req_o.mem_req_wrap = miss_start_word_q != '0;
    assign mem_req_o.mem_req_len = hpdcache_mem_len_t'(REFILL_REQ_LEN-1);
    assign mem_req_o.mem_req_size = hpdcache_mem_size_t'(REFILL_REQ_SIZE);
    assign mem_req_o.mem_req_command = HPDCACHE_MEM_READ;
    assign mem_req_o.mem_req_atomic = HPDCACHE_MEM_ATOMIC_ADD;
    assign mem_req_o.mem_req_cacheable = 1'b1;

    if ((HPDcacheCfg.u.mshrSets > 1) && (HPDcacheCfg.u.mshrWays > 1))
    begin : gen_mem_id_mshr_sets_and_ways_gt_1
        assign mem_req_o.mem_req_id = hpdcache_mem_id_t'({
                mshr_alloc_way_q, mshr_alloc_nline_q[0 +: HPDcacheCfg.mshrSetWidth]});
    end else if (HPDcacheCfg.u.mshrSets > 1) begin : gen_mem_id_mshr_sets_gt_1
        assign mem_req_o.mem_req_id = hpdcache_mem_id_t'(
                mshr_alloc_nline_q[0 +: HPDcacheCfg.mshrSetWidth]);
    end else if (HPDcacheCfg.u.mshrWays > 1) begin : gen_mem_id_mshr_ways_gt_1
        assign mem_req_o.mem_req_id = hpdcache_mem_id_t'(mshr_alloc_way_q);
    end else begin : gen_mem_id_mshr_sets_and_ways_eq_1
        assign mem_req_o.mem_req_id = '0;
    end

    always_ff @(posedge clk_i or negedge rst_ni)
    begin : miss_req_fsm_internal_ff
        if (!rst_ni) begin
            mshr_alloc_way_q <= '0;
            miss_start_word_q <= '0;
            mshr_alloc_nline_q <= '0;
        end else begin
            if (mshr_alloc) begin
                mshr_alloc_way_q <= mshr_alloc_way_d;
                miss_start_word_q <= critical_refill_word(mshr_alloc_word_i, mshr_alloc_need_rsp_i,
                                                         mshr_alloc_dirty_i, mshr_alloc_is_prefetch_i);
                mshr_alloc_nline_q <= mshr_alloc_nline_i;
            end
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni)
    begin : miss_req_fsm_ff
        if (!rst_ni) begin
            miss_req_fsm_q <= MISS_REQ_IDLE;
        end else begin
            miss_req_fsm_q <= miss_req_fsm_d;
        end
    end
    //  }}}

    //  Refill FSM
    //  {{{

    //      a refill can start once its response has arrived, or with streaming refills, once its
    //      first chunk has (so that the MSHR is read, and the refill registers set, while writing
    //      the first chunk)
    logic refill_start_ok;
    assign refill_start_ok = refill_fifo_resp_meta_rok &
                             (!REFILL_STREAM || refill_fifo_resp_meta_rdata.is_inval ||
                              refill_fifo_resp_data_rok);

    //      ask permission to the refill arbiter if there is a pending refill
    assign refill_req_valid_o  = refill_fsm_q == REFILL_IDLE ? refill_start_ok : 1'b0;

    always_comb
    begin : miss_resp_fsm_comb
        refill_updt_sel_victim_o = 1'b0;
        refill_set_o            = '0;
        refill_way              = '0;
        refill_dirty            = 1'b0;
        refill_write_dir_o      = 1'b0;
        refill_write_data_o     = 1'b0;
        refill_updt_rtab_o      = 1'b0;
        refill_cnt_d            = refill_cnt_q;
        refill_err_d            = refill_err_q;

        refill_dirty_wdata      = refill_dirty_wdata_q;
        refill_dirty_be         = refill_dirty_be_q;
        refill_dirty_valid      = 1'b0;
        refill_dirty_wuser      = HPDcacheCfg.u.userEn ? refill_dirty_wuser_q : '0;

        inval_check_dir_o       = 1'b0;
        inval_write_dir_o       = 1'b0;

        refill_core_rsp_valid   = 1'b0;
        refill_core_rsp_sid     = '0;
        refill_core_rsp_tid     = '0;
        refill_core_rsp_error   = 1'b0;
        refill_core_rsp_word    = '0;

        refill_fifo_resp_meta_r = 1'b0;
        refill_fifo_resp_data_r = 1'b0;

        mshr_ack_cs             = 1'b0;
        mshr_ack                = 1'b0;

        refill_fsm_d            = refill_fsm_q;

        case (refill_fsm_q)
            //  Wait for refill responses
            //  {{{
            REFILL_IDLE: begin
                if (refill_start_ok) begin
                    //  anticipate the activation of the MSHR independently of the grant signal from
                    //  the refill arbiter. This is to avoid the introduction of unnecessary timing
                    //  paths (however there could be a minor augmentation of the power consumption)
                    mshr_ack_cs = ~refill_fifo_resp_meta_rdata.is_inval;

                    //  if the permission is granted, start refilling
                    if (refill_req_ready_i) begin
                        refill_set_o = mshr_ack_cache_set;

                        if (refill_fifo_resp_meta_rdata.is_inval) begin
                            //  check for a match with the line being invalidated in the cache dir
                            inval_check_dir_o = 1'b1;

                            refill_fsm_d = REFILL_INVAL;
                        end else begin
                            //  read the MSHR and reset the valid bit for the corresponding entry
                            mshr_ack = ~refill_fifo_resp_meta_rdata.is_inval;

                            //  initialize the counter for refill words
                            refill_cnt_d = 0;
                            refill_err_d = 1'b0;
                            refill_fsm_d = REFILL_WRITE;
                        end
                    end
                end
            end
            //  }}}

            //  Write refill data into the cache
            //  {{{
            REFILL_WRITE: begin
                automatic logic is_prefetch;
                automatic hpdcache_uint core_rsp_word;

                //  With streaming refills, wait for each chunk of the refill to arrive
                if (!REFILL_STREAM || refill_fifo_resp_data_rok) begin
                    //  Respond to the core (when needed)
                    if (refill_cnt_q == 0) begin
                        core_rsp_word = hpdcache_uint'(mshr_ack_word)/HPDcacheCfg.u.accessWords;

                        if (core_rsp_word == hpdcache_uint'(refill_word_o) / HPDcacheCfg.u.accessWords) begin
                            refill_core_rsp_valid = mshr_ack_need_rsp && !early_rsp_sent;
                            refill_dirty_valid = mshr_ack_dirty;
                        end

                        refill_core_rsp_sid = mshr_ack_src_id;
                        refill_core_rsp_tid = mshr_ack_req_id;
                        refill_core_rsp_error = refill_is_error_o;
                        refill_core_rsp_word = hpdcache_word_t'(
                            hpdcache_uint'(mshr_ack_word)/HPDcacheCfg.u.reqWords);
                    end else begin
                        automatic hpdcache_uint refill_cnt;

                        core_rsp_word = hpdcache_uint'(refill_core_rsp_word_q)/
                                                       HPDcacheCfg.u.accessWords;
                        refill_cnt = hpdcache_uint'(refill_word_o)/HPDcacheCfg.u.accessWords;

                        if (core_rsp_word == refill_cnt) begin
                            refill_core_rsp_valid = refill_need_rsp_q;
                            refill_dirty_valid = refill_dirty_q;
                        end

                        refill_core_rsp_sid = refill_sid_q;
                        refill_core_rsp_tid = refill_tid_q;
                        refill_core_rsp_error = refill_is_error_o;
                        refill_core_rsp_word = hpdcache_word_t'(
                            hpdcache_uint'(refill_core_rsp_word_q)/HPDcacheCfg.u.reqWords);
                    end

                    //  Write the the data in the cache data array
                    if (refill_cnt_q == 0) begin
                        refill_set_o = mshr_ack_cache_set;
                        refill_way = mshr_ack_cache_way;
                        is_prefetch = mshr_ack_is_prefetch;
                        refill_dirty = mshr_ack_dirty;
                        refill_dirty_wdata = mshr_ack_wdata;
                        refill_dirty_be = mshr_ack_be;
                        refill_dirty_wuser = HPDcacheCfg.u.userEn ? mshr_ack_wuser : '0;
                    end else begin
                        refill_set_o = refill_set_q;
                        refill_way = refill_way_q;
                        is_prefetch = refill_is_prefetch_q;
                        refill_dirty = refill_dirty_q;
                        refill_dirty_wdata = refill_dirty_wdata_q;
                        refill_dirty_be = refill_dirty_be_q;
                        refill_dirty_wuser = HPDcacheCfg.u.userEn ? refill_dirty_wuser_q : '0;
                    end
                    refill_write_data_o = ~refill_is_error_o;

                    //  Consume chunk of data from the FIFO buffer in the memory interface
                    refill_fifo_resp_data_r = 1'b1;
                    refill_err_d = refill_stream_err;

                    //  Update directory on the last chunk of data
                    refill_cnt_d = refill_cnt_q + hpdcache_word_t'(HPDcacheCfg.u.accessWords);

                    if (hpdcache_uint'(refill_cnt_q) == REFILL_LAST_CHUNK_WORD) begin
                        if (REFILL_LAST_CHUNK_WORD == 0) begin
                            //  Special case: if the cache-line data can be written in a single cycle,
                            //  wait an additional cycle to write the directory. This allows to prevent
                            //  a RAM-to-RAM timing path between the MSHR and the DIR.
                            refill_fsm_d = REFILL_WRITE_DIR;
                        end else begin
                            //  Write the new entry in the cache directory
                            refill_write_dir_o = 1'b1;

                            //  Update the victim selection. Only in the following cases:
                            //  - There is no error in response AND
                            //  - It is a prefetch and the cfg_prefetch_updt_sel_victim_i is set OR
                            //  - It is a read miss.
                            refill_updt_sel_victim_o = ~refill_is_error_o &
                                                       (~is_prefetch |
                                                        cfg_prefetch_updt_sel_victim_i);

                            //  Update dependency flags in the retry table
                            refill_updt_rtab_o  = 1'b1;

                            //  consume the response from the network
                            refill_fifo_resp_meta_r = 1'b1;

                            refill_fsm_d = REFILL_IDLE;
                        end
                    end
                end
            end
            //  }}}

            //  Write cache directory (this state is only visited when ACCESS_WORDS == CL_WORDS,
            //  this is when the entire cache-line can be written in a single cycle)
            //  {{{
            REFILL_WRITE_DIR: begin
                //  Select the target set and way
                refill_set_o = refill_set_q;
                refill_way = refill_way_q;

                //  Write the new entry in the cache directory
                refill_write_dir_o  = 1'b1;

                //  Update the victim selection. Only in the following cases:
                //  - There is no error in response AND
                //  - It is a prefetch and the cfg_prefetch_updt_sel_victim_i is set OR
                //  - It is a read miss.
                refill_updt_sel_victim_o  = ~refill_is_error_o &
                                           (~refill_is_prefetch_q | cfg_prefetch_updt_sel_victim_i);

                //  Update dependency flags in the retry table
                refill_updt_rtab_o = 1'b1;

                //  consume the response from the network
                refill_fifo_resp_meta_r = 1'b1;

                refill_fsm_d = REFILL_IDLE;
            end
            //  }}}

            //  Invalidate the target cacheline (if it matches a valid cacheline)
            //  {{{
            REFILL_INVAL: begin
                //  Invalidate if there is a match
                inval_write_dir_o = inval_hit_i;

                //  consume the invalidation from the network
                refill_fifo_resp_meta_r = 1'b1;

                refill_fsm_d = REFILL_IDLE;
            end

            default: begin
`ifndef HPDCACHE_ASSERT_OFF
                assert (1) $error("miss_handler: illegal state");
`endif
            end
        endcase
    end

    //  With streaming refills, the metadata is pushed with the first flit, before the error of the
    //  following ones is known: the error of a refill is accumulated from that of its chunks as
    //  they are written (so that a response to the core, or the directory entry, also accounts
    //  for those of the chunks before)
    assign refill_stream_err = refill_err_q | ((refill_fsm_q == REFILL_WRITE) & refill_chunk_err);
    assign refill_is_error_o = REFILL_STREAM ? refill_stream_err :
                               (refill_fifo_resp_meta_rdata.r_error == HPDCACHE_MEM_RESP_NOK);

    assign refill_busy_o  = (refill_fsm_q != REFILL_IDLE);
    assign refill_nline_o = {refill_tag_q, refill_set_q};
    assign refill_first_word = critical_refill_word(mshr_ack_word, mshr_ack_need_rsp,
                                                    mshr_ack_dirty, mshr_ack_is_prefetch);
    // Keep the count in transfer order and the SRAM write index in address order.
    assign refill_word_o = refill_cnt_q == 0 ? refill_first_word : refill_start_word_q + refill_cnt_q;

    assign inval_nline_o = refill_fifo_resp_meta_rdata.inval_nline;

    assign mshr_check_tag = mshr_check_nline_i[HPDcacheCfg.setWidth +: HPDcacheCfg.tagWidth];
    assign mshr_check_set = mshr_check_offset_i[HPDcacheCfg.clOffsetWidth +: HPDcacheCfg.setWidth];

    if (HPDcacheCfg.u.mshrSets > 1) begin : gen_mshr_set_gt_1
        //  MSHR ack set and way
        assign mshr_ack_set = refill_fifo_resp_meta_rdata.r_id[0 +: HPDcacheCfg.mshrSetWidth];
        if (HPDcacheCfg.u.mshrWays > 1) begin : gen_mshr_ack_way_gt_1
            assign mshr_ack_way = refill_fifo_resp_meta_rdata.r_id[HPDcacheCfg.mshrSetWidth +:
                                                                   HPDcacheCfg.mshrWayWidth];
        end else begin : gen_mshr_ack_way_eq_1
            assign mshr_ack_way = '0;
        end
    end else begin : gen_mshr_set_eq_1
        //  MSHR ack set and way
        assign mshr_ack_set = '0;
        if (HPDcacheCfg.u.mshrWays > 1) begin : gen_mshr_ack_way_gt_1
            assign mshr_ack_way = refill_fifo_resp_meta_rdata.r_id[0 +: HPDcacheCfg.mshrWayWidth];
        end else begin : gen_mshr_ack_way_eq_1
            assign mshr_ack_way = '0;
        end
    end

    //  Write the new entry in the cache directory
    //  In case of error in the refill response, invalidate pre-allocated cache directory entry
    assign refill_dir_entry_o = '{
        valid   : ~refill_is_error_o,
        wback   : ~refill_is_error_o & refill_wback_q,
        dirty   : ~refill_is_error_o & refill_dirty_q,
        fetch   : 1'b0,
        tag     : refill_tag_q,
        default :'0
    };

    assign refill_core_rsp.rdata   = refill_core_rsp_rdata;
    assign refill_core_rsp.sid     = refill_core_rsp_sid;
    assign refill_core_rsp.tid     = refill_core_rsp_tid;
    assign refill_core_rsp.error   = refill_core_rsp_error;
    assign refill_core_rsp.aborted = 1'b0;
    assign refill_core_rsp.hit     = 1'b0;
    assign refill_core_rsp.ruser   = HPDcacheCfg.u.userEn ? refill_core_rsp_ruser : '0;

    hpdcache_rsp_t buffered_refill_rsp, early_rsp;
    logic buffered_refill_valid, early_rsp_fire;

    hpdcache_fifo_reg #(
        .FIFO_DEPTH  (1),
        .FEEDTHROUGH (HPDcacheCfg.u.refillCoreRspFeedthrough),
        .fifo_data_t (hpdcache_rsp_t)
    ) i_refill_core_rsp_buf(
        .clk_i,
        .rst_ni,
        .w_i         (refill_core_rsp_valid),
        .wok_o       (/*unused*/),
        .wdata_i     (refill_core_rsp),
        .r_i         (1'b1),  //  core shall always be ready to consume a response
        .rok_o       (buffered_refill_valid),
        .rdata_o     (buffered_refill_rsp)
    );

    assign refill_core_rsp_valid_o = buffered_refill_valid || early_rsp_fire;
    assign refill_core_rsp_o = early_rsp_fire ? early_rsp : buffered_refill_rsp;

    if (REFILL_WRAP && !REFILL_STREAM) begin : gen_early_refill_rsp
        // Track only the request metadata needed to forward a clean load. The regular
        // refill still waits for RLAST and retains control of cache installation and errors.
        localparam int NumSlots = HPDcacheCfg.u.mshrSets * HPDcacheCfg.u.mshrWays;
        typedef logic [hpdcache_max(1, $clog2(NumSlots))-1:0] slot_t;
        typedef logic [hpdcache_max(1, $clog2(ACCESS_MEM_RATIO))-1:0] beat_t;
        typedef struct packed {
            logic               eligible;
            hpdcache_req_sid_t  sid;
            hpdcache_req_tid_t  tid;
            hpdcache_word_t     lane;
        } early_req_t;

        early_req_t [NumSlots-1:0] requests_q;
        early_req_t alloc_req_q;
        logic [NumSlots-1:0] sent_q;
        early_req_t req;
        slot_t rx_slot, issue_slot, refill_slot, pending_slot_q;
        hpdcache_rsp_t pending_rsp_q;
        logic pending_q, cancel, accept_beat, critical_chunk;
        beat_t beat_q, beat;
        logic first_chunk_q;
        logic chunk_error;
        logic [ACCESS_MEM_RATIO-1:0][HPDcacheCfg.u.memDataWidth-1:0] data_q, data;
        logic [ACCESS_MEM_RATIO-1:0][HPDcacheCfg.u.wordUserWidth-1:0] user_q, user_bits;
        hpdcache_req_data_t [REFILL_REQ_RATIO-1:0] data_lanes;
        assign data_lanes = data;

        assign rx_slot = NumSlots == 1 ? '0 : slot_t'(mem_resp_i.mem_resp_r_id);
        assign issue_slot = NumSlots == 1 ? '0 : slot_t'(mem_req_o.mem_req_id);
        assign refill_slot = NumSlots == 1 ? '0 : slot_t'(refill_fifo_resp_meta_rdata.r_id);
        assign req = requests_q[rx_slot];
        assign accept_beat = mem_resp_valid_i && mem_resp_ready_o && !mem_resp_inval_i;
        assign beat = mem_resp_first_q ? '0 : beat_q;
        assign critical_chunk = (mem_resp_first_q || first_chunk_q) &&
                                hpdcache_uint'(beat) == ACCESS_MEM_RATIO - 1;
        assign chunk_error = mem_resp_acc_error_d == HPDCACHE_MEM_RESP_NOK;

        for (genvar i = 0; i < ACCESS_MEM_RATIO; ++i) begin : gen_beat
            assign data[i] = beat == beat_t'(i) ? mem_resp_i.mem_resp_r_data : data_q[i];
            assign user_bits[i] = HPDcacheCfg.u.userEn && beat == beat_t'(i) ?
                                  HPDcacheCfg.u.wordUserWidth'(mem_resp_i.mem_resp_r_user) : user_q[i];
        end

        // Leave the normal response path available to cache hits and to the fill FSM.
        // If the normal refill overtakes a pending early response, let it respond instead.
        assign cancel = mshr_ack && refill_slot == pending_slot_q;
        assign early_rsp_fire = pending_q && !cancel && !early_rsp_block_i &&
                               !buffered_refill_valid;
        assign early_rsp = pending_rsp_q;
        logic sent_for_refill_q;
        assign early_rsp_sent = sent_for_refill_q;

        always_ff @(posedge clk_i or negedge rst_ni) begin
            if (!rst_ni) begin
                alloc_req_q <= '0;
                requests_q <= '0;
                sent_q <= '0;
                sent_for_refill_q <= 1'b0;
                pending_q <= 1'b0;
                pending_slot_q <= '0;
                pending_rsp_q <= '0;
                beat_q <= '0;
                first_chunk_q <= 1'b0;
                data_q <= '0;
                user_q <= '0;
            end else begin
                if (mshr_alloc) begin
                    alloc_req_q.eligible <= mshr_alloc_need_rsp_i && !mshr_alloc_dirty_i &&
                                            !mshr_alloc_is_prefetch_i;
                    alloc_req_q.sid <= mshr_alloc_sid_i;
                    alloc_req_q.tid <= mshr_alloc_tid_i;
                    alloc_req_q.lane <= hpdcache_word_t'(
                        (hpdcache_uint'(mshr_alloc_word_i) / HPDcacheCfg.u.reqWords) % REFILL_REQ_RATIO);
                end
                if (mem_req_valid_o && mem_req_ready_i) begin
                    requests_q[issue_slot] <= alloc_req_q;
                    sent_q[issue_slot] <= 1'b0;
                end
                if (early_rsp_fire) sent_q[pending_slot_q] <= 1'b1;
                if (mshr_ack) sent_for_refill_q <= sent_q[refill_slot];

                if (early_rsp_fire || cancel) pending_q <= 1'b0;
                if (accept_beat) begin
                    if (mem_resp_first_q || first_chunk_q) begin
                        data_q <= data;
                        user_q <= user_bits;
                    end
                    beat_q <= beat + 1'b1;
                    first_chunk_q <= (mem_resp_first_q || first_chunk_q) && !critical_chunk &&
                                     !mem_resp_i.mem_resp_r_last;
                    if (critical_chunk && req.eligible && (!pending_q || early_rsp_fire || cancel)) begin
                        pending_q <= 1'b1;
                        pending_slot_q <= rx_slot;
                        pending_rsp_q <= '{
                            sid: req.sid,
                            tid: req.tid,
                            rdata: data_lanes[req.lane],
                            ruser: HPDcacheCfg.u.userEn ? hpdcache_req_user_t'(and_reduce_user(user_bits)) : '0,
                            error: chunk_error,
                            default: '0
                        };
                    end
                end
            end
        end
    end else begin : gen_without_early_refill_rsp
        assign early_rsp = '0;
        assign early_rsp_fire = 1'b0;
        assign early_rsp_sent = 1'b0;
    end

    //  refill's width is bigger than the width of the core's interface
    if (REFILL_REQ_RATIO > 1) begin : gen_core_rsp_data_mux
        hpdcache_mux #(
            .NINPUT      (REFILL_REQ_RATIO),
            .DATA_WIDTH  (HPDcacheCfg.reqDataWidth)
        ) data_read_rsp_mux_i(
            .data_i      (refill_data_o),
            .sel_i       (refill_core_rsp_word[0 +: $clog2(REFILL_REQ_RATIO)]),
            .data_o      (refill_core_rsp_rdata)
        );
        if (HPDcacheCfg.u.userEn) begin : gen_refill_core_rsp_ruser_useren
            hpdcache_mux #(
                .NINPUT      (REFILL_REQ_RATIO),
                .DATA_WIDTH  (HPDcacheCfg.u.reqWords*HPDcacheCfg.u.wordUserWidth)
            ) user_read_rsp_mux_i(
                .data_i      (refill_user_o),
                .sel_i       (refill_core_rsp_word[0 +: $clog2(REFILL_REQ_RATIO)]),
                .data_o      (refill_core_rsp_ruser)
            );
       end else begin : gen_refill_core_rsp_ruser_default
           assign refill_core_rsp_ruser = '0;
       end
    end

    //  refill's width is equal to the width of the core's interface
    else begin : gen_core_rsp_eqsize
        assign refill_core_rsp_rdata = refill_data_o;
        assign refill_core_rsp_ruser = HPDcacheCfg.u.userEn ? refill_user_o : '0;
    end

    // accumulate error accross multi-flit response
    hpdcache_mem_error_e mem_resp_acc_error_q, mem_resp_acc_error_d;

    assign mem_resp_acc_error_d = (mem_resp_acc_error_q == HPDCACHE_MEM_RESP_NOK)
                                ? HPDCACHE_MEM_RESP_NOK
                                : mem_resp_i.mem_resp_r_error;

    always_ff @(posedge clk_i or negedge rst_ni)
    begin : mem_resp_acc_error_ff
        if (!rst_ni) begin
            mem_resp_acc_error_q <= HPDCACHE_MEM_RESP_OK;
        end else if (mem_resp_valid_i && mem_resp_ready_o) begin
            mem_resp_acc_error_q <= mem_resp_i.mem_resp_r_last ? HPDCACHE_MEM_RESP_OK
                                                               : mem_resp_acc_error_d;
        end
    end

    assign refill_fifo_resp_meta_wdata = '{
        r_error    : mem_resp_acc_error_d,
        r_id       : mem_resp_i.mem_resp_r_id,
        is_inval   : mem_resp_inval_i,
        inval_nline: mem_resp_inval_nline_i
    };

    hpdcache_fifo_reg #(
        .FIFO_DEPTH  (REFILL_BYPASS ? 1 : HPDcacheCfg.u.refillFifoDepth),
        .fifo_data_t (mem_resp_metadata_t)
    ) i_r_metadata_fifo (
        .clk_i,
        .rst_ni,

        .w_i    (refill_fifo_resp_meta_w),
        .wok_o  (refill_fifo_resp_meta_wok),
        .wdata_i(refill_fifo_resp_meta_wdata),

        .r_i    (refill_fifo_resp_meta_r),
        .rok_o  (refill_fifo_resp_meta_rok),
        .rdata_o(refill_fifo_resp_meta_rdata)
    );

    hpdcache_data_resize #(
        .WR_WIDTH (HPDcacheCfg.u.memDataWidth),
        .RD_WIDTH (HPDcacheCfg.accessWidth),
        .DEPTH    (HPDcacheCfg.u.refillFifoDepth),
        .FEEDTHROUGH (REFILL_ELASTIC)
    ) i_data_resize(
        .clk_i,
        .rst_ni,

        .w_i    (refill_fifo_resp_data_w),
        .wok_o  (refill_fifo_resp_data_wok),
        .wdata_i(mem_resp_i.mem_resp_r_data),
        .wlast_i(mem_resp_i.mem_resp_r_last),

        .r_i    (refill_fifo_resp_data_r),
        .rok_o  (refill_fifo_resp_data_rok),
        .rdata_o(refill_fifo_resp_data_rdata),
        .rlast_o(/* unused */)
    );

    if (REFILL_STREAM) begin : gen_refill_stream_err
        //  error of each flit, travelling with its data (written and read with it, so it is never
        //  full nor empty when the data FIFO is not)
        logic [REFILL_ERR_RD_WIDTH-1:0] refill_fifo_resp_err_rdata;

        hpdcache_data_resize #(
            .WR_WIDTH (REFILL_ERR_WR_WIDTH),
            .RD_WIDTH (REFILL_ERR_RD_WIDTH),
            .DEPTH    (HPDcacheCfg.u.refillFifoDepth),
            .FEEDTHROUGH (REFILL_ELASTIC)
        ) i_err_resize(
            .clk_i,
            .rst_ni,

            .w_i    (refill_fifo_resp_data_w),
            .wok_o  (/* use refill_fifo_resp_data_wok */),
            .wdata_i({REFILL_ERR_WR_WIDTH{
                         mem_resp_i.mem_resp_r_error == HPDCACHE_MEM_RESP_NOK}}),
            .wlast_i(mem_resp_i.mem_resp_r_last),

            .r_i    (refill_fifo_resp_data_r),
            .rok_o  (/* use refill_fifo_resp_data_rok */),
            .rdata_o(refill_fifo_resp_err_rdata),
            .rlast_o(/* unused */)
        );

        assign refill_chunk_err = |refill_fifo_resp_err_rdata;
    end else begin : gen_refill_no_stream_err
        assign refill_chunk_err = 1'b0;
    end

    if (HPDcacheCfg.u.userEn) begin : gen_refill_fifo_resp_data_ruser_useren
        hpdcache_data_resize #(
            .WR_WIDTH (HPDcacheCfg.u.wordUserWidth*HPDcacheCfg.wordsPerMemFlit),
            .RD_WIDTH (HPDcacheCfg.u.wordUserWidth*ACCESS_MEM_RATIO),
            .DEPTH    (HPDcacheCfg.u.refillFifoDepth),
            .FEEDTHROUGH (REFILL_ELASTIC)
        ) i_user_resize(
            .clk_i,
            .rst_ni,

            .w_i    (refill_fifo_resp_data_w),
            .wok_o  (/* use refill_fifo_resp_data_wok */),
            .wdata_i(mem_resp_i.mem_resp_r_user),
            .wlast_i(mem_resp_i.mem_resp_r_last),

            .r_i    (refill_fifo_resp_data_r),
            .rok_o  (/* unused */),
            .rdata_o(refill_fifo_resp_data_ruser),
            .rlast_o(/* unused */)
        );
    end else begin : gen_refill_fifo_resp_data_ruser_default
        assign refill_fifo_resp_data_ruser = '0;
    end

    //  Refill data multiplexing logic
    //  Multiplexing has a byte granularity
    //  REFILL_REQ_RATIO is always greater or equal to 1
    //  Use `accessBytes` bytes long signals
    logic [HPDcacheCfg.accessBytes-1:0][atomSz-1:0] clean_data;
    hpdcache_refill_user_t clean_user;
    assign clean_data = refill_fifo_resp_data_rdata;
    // And reduce in case we have replicated user bits.
    assign clean_user = HPDcacheCfg.u.userEn ? and_reduce_user(refill_fifo_resp_data_ruser) : '0;

    if (HPDcacheCfg.u.wbEn) begin : gen_refill_dirty_data
        logic [HPDcacheCfg.accessBytes-1:0]      dirty_be;
        logic [HPDcacheCfg.accessBytes-1:0][atomSz-1:0] dirty_data;
        hpdcache_refill_user_t dirty_user;
        logic [HPDcacheCfg.accessBytes-1:0][atomSz-1:0] refill_data;

        assign dirty_be   = {REFILL_REQ_RATIO{refill_dirty_be}};
        assign dirty_data = {REFILL_REQ_RATIO{refill_dirty_wdata}};
        assign dirty_user = HPDcacheCfg.u.userEn ? {REFILL_REQ_RATIO{refill_dirty_wuser}} : '0;

        //  Iterate on all `accessBytes` bytes
        for (genvar i = 0; i < HPDcacheCfg.accessBytes; i++) begin : gen_refill_mux
            logic dirty_sel;
            //  Locate each byte to be replaced in the refill data
            //  The i-th byte is replaced if:
            //  1) The refill counter is pointing to the correct refill data slice AND
            //  2) The refill has dirty data to be coalesced AND
            //  3) The i-th byte is dirty
            if (REFILL_REQ_RATIO > 1) begin : gen_refill_sel_diffsize
                always_comb begin
                    automatic hpdcache_uint v_current_rsp;
                    v_current_rsp = i / HPDcacheCfg.reqDataBytes;

                    dirty_sel = refill_dirty_valid && dirty_be[i] &&
                                v_current_rsp == refill_core_rsp_word[$clog2(REFILL_REQ_RATIO)-1:0];
                end
            end else begin : gen_refill_sel_eqsize
                assign dirty_sel = refill_dirty_valid && dirty_be[i];
            end
            assign refill_data[i] = dirty_sel ? dirty_data[i] : clean_data[i];
        end
        assign refill_data_o = hpdcache_refill_data_t'(refill_data);
        if (HPDcacheCfg.u.userEn) begin : gen_refill_user_o_useren
            // XXX TODO This assumes exactly one user field per 'accessBytes'
            assign refill_user_o = (refill_dirty_valid && (dirty_be != 0)) ? dirty_user : clean_user;
        end else begin : gen_refill_user_o_default
            assign refill_user_o = '0;
        end

    end else begin : gen_refill_no_dirty_data
        // Reshape data to the expected type
        assign refill_data_o = hpdcache_refill_data_t'(clean_data);
        assign refill_user_o = hpdcache_refill_user_t'(clean_user);
    end

    if (REFILL_BYPASS) begin : gen_refill_bypass
        // Capture the first beat's metadata while backpressuring the memory port.
        // The producer holds that beat until the refill has the RAM port and writes it.
        assign refill_fifo_resp_meta_w = mem_resp_valid_i &&
               (mem_resp_inval_i || (mem_resp_first_q && !refill_fifo_resp_meta_rok));
        assign refill_fifo_resp_data_w = mem_resp_valid_i && !mem_resp_inval_i;
        assign mem_resp_ready_o = mem_resp_valid_i &&
               (mem_resp_inval_i ? refill_fifo_resp_meta_wok : refill_fifo_resp_data_wok);
    end else begin : gen_refill_buffered
        //      The metadata of a refill response is pushed with its last flit, once the whole
        //      cacheline is buffered, or with streaming refills, with its first flit
        logic mem_resp_meta_flit;
        assign mem_resp_meta_flit = REFILL_STREAM ? mem_resp_first_q : mem_resp_i.mem_resp_r_last;

        //      The DATA fifo is only used for refill responses
        assign refill_fifo_resp_data_w = mem_resp_valid_i &
                ((refill_fifo_resp_meta_wok | ~mem_resp_meta_flit) &
                ~mem_resp_inval_i);

        //      The METADATA fifo is used for both refill responses and invalidations
        assign refill_fifo_resp_meta_w = mem_resp_valid_i &
                ((refill_fifo_resp_data_wok & mem_resp_meta_flit) |
                mem_resp_inval_i);

        always_comb
        begin : mem_resp_ready_comb
            mem_resp_ready_o = 1'b0;
            if (mem_resp_valid_i) begin
                if (mem_resp_inval_i) begin
                    mem_resp_ready_o = refill_fifo_resp_meta_wok;
                end else begin
                    mem_resp_ready_o = (refill_fifo_resp_meta_wok | ~mem_resp_meta_flit) &
                                        refill_fifo_resp_data_wok;
                end
            end
        end
    end

    //      The next refill flit is the first of a response after the last of the previous one
    always_ff @(posedge clk_i or negedge rst_ni)
    begin : mem_resp_first_ff
        if (!rst_ni) begin
            mem_resp_first_q <= 1'b1;
        end else if (mem_resp_valid_i && mem_resp_ready_o && !mem_resp_inval_i) begin
            mem_resp_first_q <= mem_resp_i.mem_resp_r_last;
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni)
    begin : miss_resp_fsm_ff
        if (!rst_ni) begin
            refill_fsm_q <= REFILL_IDLE;
        end else begin
            refill_fsm_q <= refill_fsm_d;
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni)
    begin : miss_resp_fsm_internal_ff
        if (!rst_ni) begin
            refill_set_q <= '0;
            refill_way_q <= '0;
            refill_tag_q <= '0;
            refill_sid_q <= '0;
            refill_tid_q <= '0;
            refill_need_rsp_q <= '0;
            refill_is_prefetch_q <= '0;
            refill_wback_q <= '0;
            refill_dirty_q <= '0;
            refill_dirty_wdata_q <= '0;
            refill_dirty_wuser_q <= '0;
            refill_dirty_be_q <= '0;
            refill_core_rsp_word_q <= '0;
            refill_cnt_q <= '0;
            refill_start_word_q <= '0;
            refill_err_q <= 1'b0;
        end else begin
            if ((refill_fsm_q == REFILL_WRITE) && (refill_cnt_q == 0)) begin
                refill_set_q <= mshr_ack_cache_set;
                refill_way_q <= mshr_ack_cache_way;
                refill_tag_q <= mshr_ack_cache_tag;
                refill_sid_q <= mshr_ack_src_id;
                refill_tid_q <= mshr_ack_req_id;
                refill_need_rsp_q <= mshr_ack_need_rsp && !early_rsp_sent;
                refill_is_prefetch_q <= mshr_ack_is_prefetch;
                refill_wback_q <= mshr_ack_wback;
                refill_dirty_q <= mshr_ack_dirty;
                refill_dirty_wdata_q <= mshr_ack_wdata;
                refill_dirty_wuser_q <= HPDcacheCfg.u.userEn ? mshr_ack_wuser : 1'b0;
                refill_dirty_be_q <= mshr_ack_be;
                refill_core_rsp_word_q <= mshr_ack_word;
                refill_start_word_q <= refill_first_word;
            end
            refill_cnt_q <= refill_cnt_d;
            refill_err_q <= refill_err_d;
        end
    end
    //  }}}
    //  }}}

    //  Miss Status Holding Register component
    //  {{{
    hpdcache_mshr #(
        .HPDcacheCfg              (HPDcacheCfg),
        .hpdcache_nline_t         (hpdcache_nline_t),
        .hpdcache_tag_t           (hpdcache_tag_t),
        .hpdcache_set_t           (hpdcache_set_t),
        .hpdcache_word_t          (hpdcache_word_t),
        .hpdcache_way_t           (hpdcache_way_t),

        .hpdcache_req_tid_t       (hpdcache_req_tid_t),
        .hpdcache_req_sid_t       (hpdcache_req_sid_t),

        .mshr_way_t               (mshr_way_t),
        .mshr_set_t               (mshr_set_t),

        .cbuf_id_t                (cbuf_id_t)
    ) hpdcache_mshr_i(
        .clk_i,
        .rst_ni,

        .empty_o                  (mshr_empty),
        .full_o                   (mshr_full_o),

        .check_i                  (mshr_check_i),
        .check_set_i              (mshr_check_set),
        .check_tag_i              (mshr_check_tag),
        .hit_o                    (mshr_check_hit_o),
        .alloc_i                  (mshr_alloc),
        .alloc_cs_i               (mshr_alloc_cs),
        .alloc_nline_i            (mshr_alloc_nline_i),
        .alloc_req_id_i           (mshr_alloc_tid_i),
        .alloc_src_id_i           (mshr_alloc_sid_i),
        .alloc_word_i             (mshr_alloc_word_i),
        .alloc_victim_way_i       (mshr_alloc_victim_way),
        .alloc_need_rsp_i         (mshr_alloc_need_rsp_i),
        .alloc_is_prefetch_i      (mshr_alloc_is_prefetch_i),
        .alloc_wback_i            (mshr_alloc_wback_i),
        .alloc_dirty_i            (mshr_alloc_dirty_i),
        .alloc_cbuf_id_i          (mshr_alloc_cbuf_id),
        .alloc_full_o             (mshr_alloc_full_o),
        .alloc_way_o              (mshr_alloc_way_d),

        .ack_i                    (mshr_ack),
        .ack_cs_i                 (mshr_ack_cs),
        .ack_set_i                (mshr_ack_set),
        .ack_way_i                (mshr_ack_way),
        .ack_req_id_o             (mshr_ack_req_id),
        .ack_src_id_o             (mshr_ack_src_id),
        .ack_cache_set_o          (mshr_ack_cache_set),
        .ack_cache_way_o          (mshr_ack_cache_way),
        .ack_cache_tag_o          (mshr_ack_cache_tag),
        .ack_word_o               (mshr_ack_word),
        .ack_need_rsp_o           (mshr_ack_need_rsp),
        .ack_is_prefetch_o        (mshr_ack_is_prefetch),
        .ack_wback_o              (mshr_ack_wback),
        .ack_dirty_o              (mshr_ack_dirty),
        .ack_cbuf_id_o            (mshr_ack_cbuf_id)
    );

    hpdcache_1hot_to_binary #(.N(HPDcacheCfg.u.ways)) victim_way_encoder_i(
        .val_i(mshr_alloc_victim_way_i),
        .val_o(mshr_alloc_victim_way)
    );

    hpdcache_decoder #(.N(HPDcacheCfg.wayIndexWidth)) victim_way_decoder_i(
        .en_i (refill_busy_o),
        .val_i(refill_way),
        .val_o(refill_way_o)
    );

    //    Indicate to the cache controller that there is no pending miss. This
    //    is, when the MSHR is empty, and the MISS handler has finished of
    //    processing the last miss response.
    assign mshr_empty_o = mshr_empty & ~refill_busy_o;
    //  }}}

    //  Coalesce Buffer
    //  {{{
    if (HPDcacheCfg.u.wbEn) begin : gen_wb_cbuf
        logic cbuf_alloc, cbuf_ack;

        assign cbuf_alloc = mshr_alloc_dirty_i && mshr_alloc;
        assign cbuf_ack   = refill_dirty && (refill_fsm_q == REFILL_WRITE) && (refill_cnt_q == 0);

        hpdcache_cbuf #(
            .HPDcacheCfg         (HPDcacheCfg),
            .hpdcache_req_data_t (hpdcache_req_data_t),
            .hpdcache_req_user_t (hpdcache_req_user_t),
            .hpdcache_req_be_t   (hpdcache_req_be_t),
            .cbuf_id_t           (cbuf_id_t)
        ) hpdcache_cbuf_i(
            .clk_i,
            .rst_ni,

            .alloc_i       (cbuf_alloc),
            .alloc_wdata_i (mshr_alloc_wdata_i),
            .alloc_wuser_i (mshr_alloc_wuser_i),
            .alloc_be_i    (mshr_alloc_be_i),
            .alloc_id_o    (mshr_alloc_cbuf_id),
            .alloc_full_o  (mshr_alloc_cbuf_full_o),

            .ack_i         (cbuf_ack),
            .ack_id_i      (mshr_ack_cbuf_id),
            .ack_wdata_o   (mshr_ack_wdata),
            .ack_wuser_o   (mshr_ack_wuser),
            .ack_be_o      (mshr_ack_be)
        );
    end else begin : gen_no_wb_cbuf
        assign mshr_alloc_cbuf_id = '0;
        assign mshr_alloc_cbuf_full_o = 1'b0;
        assign mshr_ack_wdata = '0;
        assign mshr_ack_wuser = '0;
        assign mshr_ack_be = '0;
    end
    //  }}}

    //  Assertions
    //  {{{
`ifndef HPDCACHE_ASSERT_OFF
    localparam hpdcache_uint REFILL_MEM_WORDS =
        HPDcacheCfg.u.memDataWidth/HPDcacheCfg.u.wordWidth;
    localparam hpdcache_uint REFILL_FIFO_WORDS_PER_ENTRY =
        hpdcache_max(REFILL_MEM_WORDS, HPDcacheCfg.u.accessWords);
    localparam hpdcache_uint REFILL_FIFO_WORDS =
        REFILL_FIFO_WORDS_PER_ENTRY*HPDcacheCfg.u.refillFifoDepth;

    if (!REFILL_BYPASS && !REFILL_ELASTIC &&
        REFILL_FIFO_WORDS < HPDcacheCfg.u.clWords) begin : gen_refill_depth_assertion
        $fatal(1, "the refill fifo shall be able to buffer at least a full cacheline");
    end

    if (REFILL_BYPASS) begin : gen_refill_bypass_assertion
        no_interleaved_invalidation: assert property (@(posedge clk_i) disable iff (!rst_ni)
            (refill_busy_o && !mem_resp_first_q) |-> !(mem_resp_valid_i && mem_resp_inval_i))
            else $error("a bypassed refill cannot be interrupted by an invalidation");
    end
`endif
    //  }}}

endmodule
//  }}}
// vim: ts=4 : sts=4 : sw=4 : et : tw=100 : spell : spelllang=en : fdm=marker

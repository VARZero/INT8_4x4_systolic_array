import numpy as np

'''
(내부 구현용 함수들), 실제로 사용할 함수들은 164 Line (sa_load_row_inst) 부터 참조
---------------------------------------------------------------------------------------------------------
'''

'''
#############################################################################################
sa_row(mat): 사이클별로 각 행이 들어가도록 정렬
=============================================================================================
Column is fixed (4)
mat: ?x4 Numpy Array
=> (?+3)x4 List
#############################################################################################

ex)
┌   1   2   3   4   5   ┐
|   6   7   8   9   10  |
|   11  12  13  14  15  |
└   16  17  18  19  20  ┘
=>
┌[PE] Direction 1┐ <= ┌  1   2   3   4   5   0   0   0  ┐
|[PE] Direction 2| <= |  0   6   7   8   9  10   0   0  |
|[PE] Direction 3| <= |  0   0  11  12  13  14  15   0  |
└[PE] Direction 4┘ <= └  0   0   0  16  17  18  19  20  ┘
'''
def sa_row(mat):
    out_mat = []
    row_len = mat.shape[1]
    for col in range(4):
        row_mat = []
        for front in range(col):
            row_mat.append(0)
        for idx in range(row_len):
            row_mat.append(mat[col][idx])
        for back in range(3-col):
            row_mat.append(0)
        out_mat.append(row_mat)
    return out_mat

'''
#############################################################################################
sa_col(mat): 사이클별로 각 열이 들어가도록 정렬
=============================================================================================
Row is fixed (4)
mat: 4x? Numpy Array
=> (?+3)x4 List
#############################################################################################

ex)
┌   1   2   3   4   ┐
|   5   6   7   8   |
|   9   10  11  12  |
|   13  14  15  16  |
└   17  18  19  20  ┘
=>
┌[PE] Direction 1┐ <= ┌  1   5   9  13   0   0   0 ┐
|[PE] Direction 2| <= |  0   2   6  10  14   0   0 |
|[PE] Direction 3| <= |  0   0   3   7  11  15   0 |
└[PE] Direction 4┘ <= └  0   0   0   4   8  12  16 ┘
'''
def sa_col(mat):
    out_mat = []
    col_len = mat.shape[0]
    for col in range(4):
        row_mat = []
        for front in range(col):
            row_mat.append(0)
        for idx in range(col_len):
            row_mat.append(mat[idx][col])
        for back in range(3-col):
            row_mat.append(0)
        out_mat.append(row_mat)
    return out_mat

'''
#############################################################################################
sa_axis_align(mat): LOAD A/B Inst.의 데이터 입력 형식*에 맞게 변환
                        * 두개의 64bit(FP32 값 두개: [MSB] 짝수번째 열, 홀수번째 열 [LSB] ) 
                          AXI4-Stream Transaction으로 128bit 데이터 구성
                          ex) [6, 3], [0, 9] => [0, 9, 6, 3]
=============================================================================================
Column is fixed (4)
mat: ?x4 Numpy Array
=> 2x(?*2) List
#############################################################################################

ex)
┌  1   2   3   4   0   0   0 ┐
|  0   5   6   7   8   0   0 |
|  0   0   9  10  11  12   0 |
└  0   0   0  13  14  15  16 ┘
=>
[ [0, 1], [0, 0], [5, 2], [0, 0], [6, 3], [0, 9], [7, 4], 
  [13, 10], [8, 0], [14, 11], [0, 0], [15, 12], [0, 0], [16, 0] ]
'''
def sa_axis_align(mat):
    data_align = []
    row_len = len(mat[0])
    for row in range(row_len):
        data_align.append([mat[1][row], mat[0][row]])
        data_align.append([mat[3][row], mat[2][row]])
    return data_align

'''
#############################################################################################
sa_data_list(mat): 내부 데이터가 바이너리 형태로 변환
=============================================================================================
mat: 2x? List
=> (int64)x(?+1) pynq allocate array
#############################################################################################
'''
from pynq import allocate
import struct

def sa_data_list(mat):
    transf_blks = len(mat)
    input_buffer = allocate(shape=(transf_blks+1,), dtype=np.uint64)
    input_buffer[0] = (transf_blks << 2)
    for transf_blk_num in range(transf_blks):
        lower_value = struct.unpack('i', struct.pack('f', mat[transf_blk_num][1]))[0]
        upper_value = struct.unpack('i', struct.pack('f', mat[transf_blk_num][0]))[0]
        pack = (upper_value << 32) | (lower_value & 0xFFFFFFFF)
        input_buffer[transf_blk_num+1] = pack
    return input_buffer

'''
#############################################################################################
sa_load(input_buffer, fifo_type, dma_ch_send, inbuf_print): 내부 데이터가 바이너리 형태로 변환
=============================================================================================
input_buffer: (int64)x(?+1) pynq allocate array
fifo_type: FIFO Selector, STRING "a" or "b"
dma_ch_send: DMA Send Channel
inbuf_print: input_buffer 내용 출력 여부 (0:N, 1:Y)
#############################################################################################
'''
def sa_load(input_buffer, fifo_type, dma_ch_send, inbuf_print):
    fifo_num = 0
    if fifo_type == "a":
        fifo_num = 0
    elif fifo_type == "b":
        fifo_num = 1
    else:
        print("fifo type error!")
        return

    input_buffer[0] = input_buffer[0] + fifo_num

    if inbuf_print == 1:
        for i in range(input_buffer.shape[0]):
            print(input_buffer[i])

    dma_ch_send.transfer(input_buffer)
    dma_ch_send.wait()
    print("Load Request Send")

'''
---------------------------------------------------------------------------------------------------------
(내부 구현용 함수들 끝)

[실제 접근 함수들]
'''

'''
#############################################################################################
sa_load_row_inst(mat, fifo_type, dma_ch_send): 사이클별로 각 행이 들어가도록 정렬 후 Inst.전달
=============================================================================================
Column is fixed (4)
mat: ?x4 Numpy Array
fifo_type: FIFO Selector, STRING "a" or "b"
dma_ch_send: DMA Send Channel
#############################################################################################

ex)
┌   1   2   3   4   5   ┐
|   6   7   8   9   10  |
|   11  12  13  14  15  |
└   16  17  18  19  20  ┘
=>
┌[PE] Direction 1┐ <= ┌  1   2   3   4   5   0   0   0  ┐
|[PE] Direction 2| <= |  0   6   7   8   9  10   0   0  |
|[PE] Direction 3| <= |  0   0  11  12  13  14  15   0  |
└[PE] Direction 4┘ <= └  0   0   0  16  17  18  19  20  ┘
'''
def sa_load_row_inst(mat, fifo_type, dma_ch_send):
    row_mat = sa_row(mat)
    align_mat = sa_axis_align(row_mat)
    inbuf = sa_data_list(align_mat)
    sa_load(inbuf, fifo_type, dma_ch_send, 0)

'''
#############################################################################################
sa_load_col_inst(mat, fifo_type, dma_ch_send): 사이클별로 각 열이 들어가도록 정렬 후 Inst.전달
=============================================================================================
Row is fixed (4)
mat: 4x? Numpy Array
fifo_type: FIFO Selector, STRING "a" or "b"
dma_ch_send: DMA Send Channel
#############################################################################################

ex)
┌   1   2   3   4   ┐
|   5   6   7   8   |
|   9   10  11  12  |
|   13  14  15  16  |
└   17  18  19  20  ┘
=>
┌[PE] Direction 1┐ <= ┌  1   5   9  13   0   0   0 ┐
|[PE] Direction 2| <= |  0   2   6  10  14   0   0 |
|[PE] Direction 3| <= |  0   0   3   7  11  15   0 |
└[PE] Direction 4┘ <= └  0   0   0   4   8  12  16 ┘
'''
def sa_load_col_inst(mat, fifo_type, dma_ch_send):
    col_mat = sa_col(mat)
    align_mat = sa_axis_align(col_mat)
    inbuf = sa_data_list(align_mat)
    sa_load(inbuf, fifo_type, dma_ch_send, 0)

'''
#############################################################################################
sa_run(run_cycle, latency_cycle, dma_ch_send, inbuf_print): Systolic Array 동작 요청
=============================================================================================
run_cycle: (integer) 동작에 필요한 사이클 횟수
latency_cycle: (integer) 유효한 데이터 추출에 필요한 사이클 횟수
                         지정된 사이클 이후 데이터 부터 출력
dma_ch_send: DMA Send Channel
inbuf_print: 디버깅용 inst 출력
#############################################################################################
'''
def sa_run(run_cycle, latency_cycle, dma_ch_send, inbuf_print):
    input_buffer = allocate(shape=(1,), dtype=np.uint64)
    input_buffer[0] = (latency_cycle << 9) | (run_cycle << 2) | 0x2

    if inbuf_print == 1:
        print(input_buffer[0])

    dma_ch_send.transfer(input_buffer)
    dma_ch_send.wait()
    print("Run Request Send")

'''
#############################################################################################
get_sa_result(buf_size, dma_ch_recv): 데이터 수신
=============================================================================================
buf_size: 버퍼 크기, 512비트 결과가 8개 엔트리로 나눠 저장되므로
          8*N 값으로 작성요망
dma_ch_recv: DMA Receive Channel
=> NPU 수신 데이터
#############################################################################################
'''
def get_sa_result(buf_size, dma_ch_recv):
    output_buffer = allocate(shape=(buf_size,), dtype=np.uint64)
    
    dma_ch_recv.transfer(output_buffer)
    dma_ch_recv.wait()
    print("Result received..")

    return output_buffer

'''
#############################################################################################
result_formatting(outbuf, cycles): 수신된 데이터 포매팅
=============================================================================================
outbuf: NPU 수신 데이터
cycles: 데이터 출력이 유효한 사이클 수
=> (cycles)x4x4 Numpy Array
#############################################################################################
'''
def result_formatting(outbuf, cycles):
    out_arr = np.zeros((cycles, 4, 4), dtype=np.float32)

    for cycle in range(cycles):
        for h in range(4):
            v0 = int(outbuf[(cycle*8)+(h*2)])
            low  = np.uint32(v0 & 0xFFFFFFFF).view(np.float32)
            high = np.uint32(v0 >> 32).view(np.float32)
            out_arr[cycle][h][0] = low
            out_arr[cycle][h][1] = high

            v1 = int(outbuf[(cycle*8)+(h*2)+1])
            low  = np.uint32(v1 & 0xFFFFFFFF).view(np.float32)
            high = np.uint32(v1 >> 32).view(np.float32)
            out_arr[cycle][h][2] = low
            out_arr[cycle][h][3] = high

    return out_arr


'''
#############################################################################################
result_print(out_arr): 수신된 데이터 출력 - 포맷 맞춰 출력
=============================================================================================
out_arr: NPU 수신 데이터 (cycles)x4x4 Numpy Array
#############################################################################################
ex)
[Cycle 0]
┌   30.0    70.0    110.0   150.0   ┐
|   70.0    174.0   278.0   382.0   |
|   110.0   278.0   446.0   614.0   |
└   150.0   382.0   614.0   846.0   ┘
'''
def result_print(out_arr):
    len_arr = out_arr.shape
    cycles = len_arr[0]
    for cycle in range(cycles):
        print("[Cycle "+str(cycle)+"]")
        print("┌\t"+str(out_arr[cycle,0,0])+"\t"+str(out_arr[cycle,0,1])+"\t"+str(out_arr[cycle,0,2])+"\t"+str(out_arr[cycle,0,3])+"\t┐")
        print("|\t"+str(out_arr[cycle,1,0])+"\t"+str(out_arr[cycle,1,1])+"\t"+str(out_arr[cycle,1,2])+"\t"+str(out_arr[cycle,1,3])+"\t|")
        print("|\t"+str(out_arr[cycle,2,0])+"\t"+str(out_arr[cycle,2,1])+"\t"+str(out_arr[cycle,2,2])+"\t"+str(out_arr[cycle,2,3])+"\t|")
        print("└\t"+str(out_arr[cycle,3,0])+"\t"+str(out_arr[cycle,3,1])+"\t"+str(out_arr[cycle,3,2])+"\t"+str(out_arr[cycle,3,3])+"\t┘")
        print("\n")

if __name__ == '__main__':
    from pynq import Overlay
    ol = Overlay("./sa.bit")

    sa_dma = ol.axi_dma_0
    sa_dma_send = sa_dma.sendchannel
    sa_dma_recv = sa_dma.recvchannel
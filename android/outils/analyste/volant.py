"""Réseau du volant pour Android, reconstruit à partir de celui de l’iPhone.

    python volant.py AnalystTrackNet.mlpackage volant.tflite

Mêmes poids, au bit près : l’iPhone les garde déjà sur 16 bits. Seule la disposition change, avec les
couleurs en dernier à l’entrée. Outils : tensorflow-cpu 2.22.1, coremltools, ai-edge-litert.
"""
import os
import sys

os.environ["TF_CPP_MIN_LOG_LEVEL"] = "3"
import coremltools as ct
import numpy as np
import tensorflow as tf
from ai_edge_litert.interpreter import Interpreter
from coremltools.converters.mil.frontend.milproto.load import load

source, target = sys.argv[1:3]
model = ct.models.MLModel(source, skip_model_load=True)
spec = model.get_spec()
main = load(spec, spec.specificationVersion, model.weights_dir).functions["main"]


def run(frames, dtype):
    """Rejoue le graphe de l’iPhone, opération par opération."""
    seen = {next(iter(main.inputs.values())).name: tf.cast(frames, dtype)}
    x = None
    for op in main.operations:
        if op.op_type == "const":
            continue
        i = op.inputs
        if op.op_type == "concat":
            assert i["axis"].val == 1
            x = tf.concat([seen[v.name] for v in i["values"]], -1)
        else:
            x = seen[i["x"].name]
            if op.op_type == "conv":
                assert i["groups"].val == 1 and set(i["strides"].val) == {1} and set(i["dilations"].val) == {1}
                kernel = tf.constant(i["weight"].val.transpose(2, 3, 1, 0), dtype)
                x = tf.nn.conv2d(x, kernel, 1, "SAME") + tf.constant(np.asarray(i["bias"].val), dtype)
            elif op.op_type == "relu":
                x = tf.nn.relu(x)
            elif op.op_type == "max_pool":
                assert set(i["kernel_sizes"].val) == {2} and set(i["strides"].val) == {2}
                x = tf.nn.max_pool2d(x, 2, 2, "VALID")
            elif op.op_type == "upsample_nearest_neighbor":
                x = tf.compat.v1.image.resize_nearest_neighbor(x, [x.shape[1] * 2, x.shape[2] * 2])
            elif op.op_type == "sigmoid":
                x = tf.sigmoid(x)
            else:
                assert op.op_type == "cast", op.op_type
        seen[op.outputs[0].name] = x
    return tf.transpose(x, [0, 3, 1, 2])


@tf.function(input_signature=[tf.TensorSpec([1, 288, 512, 27], tf.float32)])
def network(frames):
    return run(frames, tf.float32)


converter = tf.lite.TFLiteConverter.from_concrete_functions([network.get_concrete_function()])
converter.optimizations = [tf.lite.Optimize.DEFAULT]
converter.target_spec.supported_types = [tf.float16]
data = converter.convert()
open(target, "wb").write(data)

# Contrôle : le fichier rend les mêmes valeurs que le graphe de l’iPhone.
net = Interpreter(model_content=data, num_threads=4)
net.allocate_tensors()
frames = np.random.default_rng(1).random((1, 288, 512, 27), np.float32)
net.set_tensor(net.get_input_details()[0]["index"], frames)
net.invoke()
found = net.get_tensor(net.get_output_details()[0]["index"])
gap = np.abs(found - network(tf.constant(frames)).numpy()).max()
print({"octets": len(data), "sortie": found.shape, "ecart_max": float(gap)})
assert found.shape == (1, 8, 288, 512) and gap < 1e-4
